import Foundation
import CryptoKit
import Security

/// Live mode talks to the Relay API (`backend/`) over HTTPS with a bearer session.
/// The synthetic T-17 fixture reaches the API in the clear: end-to-end encryption waits for
/// recipient-key enrollment and portable envelopes. The offer is signed with this device's key.
struct LiveSettings: Codable, Equatable {
    var enabled = false
    var server = ""
    var recipient = "rich"
    var agent = "nova"

    private static let key = "relay.live.settings"

    static func load() -> LiveSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let settings = try? JSONDecoder().decode(LiveSettings.self, from: data) else { return LiveSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// HTTPS, or plain HTTP to this machine for the simulator.
    var url: URL? {
        guard let url = URL(string: server.trimmingCharacters(in: .whitespaces)), let host = url.host else { return nil }
        if url.scheme == "https" { return url }
        return url.scheme == "http" && (host == "localhost" || host == "127.0.0.1") ? url : nil
    }
}

/// The session token and the signing key live in the Keychain, never in defaults or the bundle.
enum LiveSecrets {
    private static let service = "relay.live"

    private static func read(_ account: String) -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true]
        var item: CFTypeRef?
        return SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess ? item as? Data : nil
    }

    private static func write(_ account: String, _ data: Data) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static var token: String {
        get { read("token").flatMap { String(data: $0, encoding: .utf8) } ?? "" }
        set { write("token", Data(newValue.utf8)) }
    }

    /// This device's Ed25519 key for signing offers. Made once, kept on the device.
    static func signingKey() throws -> Curve25519.Signing.PrivateKey {
        if let raw = read("signing-key") { return try Curve25519.Signing.PrivateKey(rawRepresentation: raw) }
        let key = Curve25519.Signing.PrivateKey()
        write("signing-key", key.rawRepresentation)
        return key
    }
}

/// The public T-17 fixture, as `examples/t17.json` has it. The API takes no other artifact for now.
enum T17Fixture {
    // examples/t17.json byte for byte, final newline included: the server compares the bytes.
    static let json = #"""
    {
      "ticket": "T-17",
      "sdk": "Messenger 2.4.0 (fixture)",
      "path": "send.ts",
      "line": 3,
      "source": "const client = new Messenger()\n\nawait client.send({ message: \"Hello\" })",
      "scope": {
        "write": [
          "send.ts"
        ],
        "allowProduction": false,
        "maxSeconds": 600
      },
      "cases": [
        {
          "input": {
            "message": "Hello"
          },
          "expected": "unknown_field"
        },
        {
          "input": {
            "text": "Hello"
          },
          "expected": "pass"
        },
        {
          "input": {
            "text": "Later"
          },
          "expected": "payload_mismatch"
        }
      ]
    }

    """#
    static let source = "const client = new Messenger()\n\nawait client.send({ message: \"Hello\" })"
    static let ticket = "T-17"

    static func digest(_ data: Data) -> String {
        "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// What the API answers for a handoff. Older versions than the one shown are ignored.
struct HandoffSnapshot: Decodable, Equatable {
    struct Board: Decodable, Equatable {
        let channel: String
        let tasks: [String: String]?
    }
    struct Outcome: Decodable, Equatable {
        let outcome: String
        let detail: String
    }
    struct FixChecks: Decodable, Equatable {
        let before: Outcome
        let after: Outcome
    }
    struct Check: Decodable, Equatable {
        let name: String
        let ok: Bool
        let detail: String
    }
    struct Checks: Decodable, Equatable {
        let fix: FixChecks
        let review: [Check]?
    }
    struct Result: Decodable, Equatable {
        let sourceRevision: String
        let candidateDigest: String
        let reviewedDigest: String?
        let verdict: String?
        let reason: String?
        let path: String
        let line: Int
        let source: String
        let diff: String
        let checks: Checks
    }
    struct Approval: Decodable, Equatable {
        let digest: String
        let by: String
        let at: String
    }

    let id: String
    let version: Int
    let state: String
    let step: String
    let finished: Bool
    let sender: String
    let recipient: String
    let agent: String
    let expiresAt: String?
    let board: Board
    let result: Result?
    let approval: Approval?
    let stopReason: String?
    let failure: String?
    let transport: String

    var reviewed: Bool { state == "awaiting_approval" && result?.verdict == "pass" && result?.reviewedDigest != nil }
    var deadline: Date? { expiresAt.flatMap(LiveClient.parseDate) }
    var taskIDs: String {
        guard let tasks = board.tasks else { return "No Board tasks yet" }
        return ["fix", "review", "approve"].compactMap { step in tasks[step].map { "#" + $0 } }.joined(separator: " → ")
    }
}

/// What Docs shows of a live result. Plain text work, kept here so it can be checked without SwiftUI.
extension HandoffSnapshot.Result {
    /// The changed line of the returned revision, as the server sent it.
    var returnedLine: String {
        let lines = source.components(separatedBy: "\n")
        return lines.indices.contains(line - 1) ? lines[line - 1] : ""
    }

    /// The field name inside `send({ … })` on that line.
    var field: String? { Self.field(in: returnedLine) }

    static func field(in line: String) -> String? {
        guard let open = line.range(of: "({"), let colon = line[open.upperBound...].firstIndex(of: ":") else { return nil }
        let name = line[open.upperBound..<colon].trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Removed and added lines of the returned diff, without its headers.
    var diffRows: [(added: Bool, text: String)] {
        diff.components(separatedBy: "\n").compactMap { line -> (added: Bool, text: String)? in
            if line.hasPrefix("+++") || line.hasPrefix("---") { return nil }
            if line.hasPrefix("+") { return (true, String(line.dropFirst())) }
            if line.hasPrefix("-") { return (false, String(line.dropFirst())) }
            return nil
        }
    }

    /// The independent reviewer passed this exact revision, every protected check included.
    var reviewerPassed: Bool {
        guard verdict == "pass", let reviewedDigest, reviewedDigest == candidateDigest,
              let checks = checks.review, !checks.isEmpty else { return false }
        return checks.allSatisfy(\.ok)
    }
}

/// An offer this device signed and may send again: the same ID, deadline and signature on every retry.
struct PendingOffer: Codable, Equatable {
    let id: String
    let sender: String
    let recipient: String
    let agent: String
    let expiresAt: String
    let signature: String

    private static let key = "relay.live.offer"

    static func load() -> PendingOffer? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(PendingOffer.self, from: $0) }
    }
    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    static func text(id: String, sender: String, recipient: String, agent: String, expiresAt: String) -> String {
        [
            "relay-offer-v1",
            "id=\(id)",
            "sender=\(sender)",
            "recipient=\(recipient)",
            "agent=\(agent)",
            "ticket=\(T17Fixture.ticket)",
            "sourceRevision=\(T17Fixture.digest(Data(T17Fixture.source.utf8)))",
            "artifactDigest=\(T17Fixture.digest(Data(T17Fixture.json.utf8)))",
            "expiresAt=\(expiresAt)",
        ].joined(separator: "\n")
    }
}

enum LiveError: LocalizedError {
    case notConfigured
    case server(status: Int, code: String, message: String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Add the Relay server’s HTTPS address and your session token in Demo controls."
        case let .server(_, _, message): message
        }
    }
    var code: String? { if case let .server(_, code, _) = self { code } else { nil } }
}

struct LiveClient {
    let base: URL
    let token: String

    init(settings: LiveSettings, token: String = LiveSecrets.token) throws {
        guard let base = settings.url, !token.isEmpty else { throw LiveError.notConfigured }
        self.base = base
        self.token = token
    }

    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }

    /// Whole seconds, so the text always carries `.000` milliseconds, as the API writes it.
    static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)))
    }

    private struct Failure: Decodable {
        struct Body: Decodable { let code: String; let message: String }
        let error: Body
    }

    private func call<T: Decodable>(_ method: String, _ path: String, _ body: [String: String]? = nil) async throws -> T {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            throw LiveError.server(status: status, code: failure?.error.code ?? "http_\(status)",
                                   message: failure?.error.message ?? "The Relay server answered \(status).")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    struct Me: Decodable { let handle: String; let name: String; let keyRegistered: Bool }
    private struct Registered: Decodable { let handle: String }

    func me() async throws -> Me { try await call("GET", "v1/me") }

    /// Signs and sends T-17. A pending offer is sent again as it was, so a retry is the same offer.
    func send(settings: LiveSettings) async throws -> HandoffSnapshot {
        let key = try LiveSecrets.signingKey()
        let me = try await me()
        let _: Registered = try await call("PUT", "v1/keys", ["publicKey": key.publicKey.rawRepresentation.base64EncodedString()])
        let offer: PendingOffer
        // Resend a pending offer as it was, while it has time left. Otherwise sign a new one.
        if let pending = PendingOffer.load(), pending.sender == me.handle,
           (Self.parseDate(pending.expiresAt) ?? .distantPast) > Date().addingTimeInterval(30) {
            offer = pending
        } else {
            let id = "offer_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(24).lowercased()
            let expiresAt = Self.stamp(Date().addingTimeInterval(600))
            let text = PendingOffer.text(id: id, sender: me.handle, recipient: settings.recipient, agent: settings.agent, expiresAt: expiresAt)
            let signature = try key.signature(for: Data(text.utf8)).base64EncodedString()
            offer = PendingOffer(id: id, sender: me.handle, recipient: settings.recipient, agent: settings.agent, expiresAt: expiresAt, signature: signature)
            offer.save()
        }
        let artifact = Data(T17Fixture.json.utf8)
        let snapshot: HandoffSnapshot
        do {
            snapshot = try await call("POST", "v1/handoffs", [
                "id": offer.id,
                "recipient": offer.recipient,
                "agent": offer.agent,
                "ticket": T17Fixture.ticket,
                "sourceRevision": T17Fixture.digest(Data(T17Fixture.source.utf8)),
                "artifact": artifact.base64EncodedString(),
                "artifactDigest": T17Fixture.digest(artifact),
                "expiresAt": offer.expiresAt,
                "signature": offer.signature,
            ])
        } catch let LiveError.server(status, code, message) where (400..<500).contains(status) {
            // The server refused this offer for good: the next send signs a new one.
            PendingOffer.clear()
            throw LiveError.server(status: status, code: code, message: message)
        }
        PendingOffer.clear()
        return snapshot
    }

    func handoff(_ id: String) async throws -> HandoffSnapshot { try await call("GET", "v1/handoffs/\(id)") }
    func revoke(_ id: String) async throws -> HandoffSnapshot { try await call("POST", "v1/handoffs/\(id)/revoke") }
    func approve(_ id: String, digest: String) async throws -> HandoffSnapshot {
        try await call("POST", "v1/handoffs/\(id)/approve", ["reviewedDigest": digest])
    }
}
