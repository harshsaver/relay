import Foundation
import CryptoKit

/// Both ends live on the demo phone. Each fresh run gets new keys.
struct SignedRun {
    struct Entry: Codable {
        var action: String
        let actor: String
        let detail: String
        let run: UUID
        let index: Int
        let previous: String
        let timestamp: Date
    }

    struct Receipt: Codable {
        var entry: Entry
        let signature: Data
    }

    struct Archive: Codable {
        let algorithm: String
        let publicKey: Data
        var receipts: [Receipt]
        let root: String
    }

    enum Failure: Error { case signature, expired, wrongTask, missing }
    private let run = UUID()
    private let sign: (Data) throws -> Data
    private let verify: (Data, Data) -> Bool
    private let key: Data
    let algorithm: String
    private(set) var receipts: [Receipt] = []
    private(set) var root = String(repeating: "0", count: 64)
    var keyID: String { String(Self.digest(key).prefix(12)).uppercased() }
    var archive: Archive { Archive(algorithm: algorithm, publicKey: key, receipts: receipts, root: root) }

    init() throws {
        if #available(iOS 26.0, macOS 26.0, *) {
            let privateKey = try MLDSA65.PrivateKey()
            let publicKey = privateKey.publicKey
            algorithm = "ML-DSA-65"
            key = publicKey.rawRepresentation
            sign = { try privateKey.signature(for: $0) }
            verify = { publicKey.isValidSignature($0, for: $1) }
        } else {
            let privateKey = Curve25519.Signing.PrivateKey()
            let publicKey = privateKey.publicKey
            algorithm = "Ed25519"
            key = publicKey.rawRepresentation
            sign = { try privateKey.signature(for: $0) }
            verify = { publicKey.isValidSignature($0, for: $1) }
        }
    }

    static func encode<T: Encodable>(_ object: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(object)
    }

    static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    mutating func add(_ action: String, by actor: String = "Harsh", detail: String = "") throws {
        let entry = Entry(action: action, actor: actor, detail: detail, run: run, index: receipts.count,
                          previous: root, timestamp: Date())
        let bytes = try Self.encode(entry)
        let signature = try sign(bytes)
        guard verify(signature, bytes) else { throw Failure.signature }
        let record = Receipt(entry: entry, signature: signature)
        root = Self.digest(try Self.encode(record))
        receipts.append(record)
    }

    func accepts(_ copy: Archive) -> Bool {
        guard !copy.receipts.isEmpty, copy.algorithm == algorithm, copy.publicKey == key,
              copy.root == root, copy.receipts.count == receipts.count else { return false }
        var previous = String(repeating: "0", count: 64)
        for (index, item) in copy.receipts.enumerated() {
            guard item.entry.run == run, item.entry.index == index, item.entry.previous == previous,
                  let bytes = try? Self.encode(item.entry), verify(item.signature, bytes),
                  let encoded = try? Self.encode(item) else { return false }
            previous = Self.digest(encoded)
        }
        return previous == root
    }

    func export() throws -> URL {
        guard accepts(archive) else { throw Failure.signature }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Relay-\(run).json")
        try Self.encode(archive).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

/// An encrypted local packet, opened only by the recipient after Accept & run.
struct TaskEnvelope {
    let ciphertext: Data
    let expiry: Date
    private var decrypt: ((Data) throws -> Data)?
    var digest: String { SignedRun.digest(ciphertext) }

    static var postQuantum: Bool {
        if #available(iOS 26.0, macOS 26.0, *) { return true }
        return false
    }

    init(payload: Data, device: String, now: Date = Date()) throws {
        let deadline = now.addingTimeInterval(600)
        let info = Data("Relay/v1/T-17/\(device)/agent/\(UUID())/\(deadline.timeIntervalSince1970)".utf8)
        expiry = deadline
        if #available(iOS 26.0, macOS 26.0, *) {
            let key = try XWingMLKEM768X25519.PrivateKey.generate()
            let suite = HPKE.Ciphersuite.XWingMLKEM768X25519_SHA256_AES_GCM_256
            var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: suite, info: info)
            let header = sender.encapsulatedKey
            ciphertext = try sender.seal(payload)
            decrypt = { bytes in
                var receiver = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: info, encapsulatedKey: header)
                return try receiver.open(bytes)
            }
        } else {
            let key = Curve25519.KeyAgreement.PrivateKey()
            let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
            var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: suite, info: info)
            let header = sender.encapsulatedKey
            ciphertext = try sender.seal(payload)
            decrypt = { bytes in
                var receiver = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: info, encapsulatedKey: header)
                return try receiver.open(bytes)
            }
        }
    }

    mutating func accept(expected: Data, now: Date = Date()) throws {
        guard let open = decrypt else { throw SignedRun.Failure.missing }
        decrypt = nil
        guard now < expiry else { throw SignedRun.Failure.expired }
        guard try open(ciphertext) == expected else { throw SignedRun.Failure.wrongTask }
    }
}
