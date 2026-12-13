import Foundation
import Observation

enum RelayPage: String, CaseIterable, Identifiable {
    case find = "Find My", devices = "Nearby devices", nearby = "Discover"
    case intro = "NameDrop", identity = "Agent ID", drop = "AirDrop"
    case packet = "Review handoff", receive = "Incoming task", track = "Find My Agent"
    case call = "Incoming call", talk = "FaceTime for agents", results = "Test results"
    case preview = "Try the fix", approved = "Owner approval", audit = "Signed activity"
    case tamper = "Integrity check", revoke = "Revoke access", stopped = "Stopped"
    case declined = "Declined", offline = "Device offline"
    var id: Self { self }
    var map: Bool { self == .find || self == .devices }
}

enum DocPage: String, Identifiable {
    case example, fixed
    var id: Self { self }
}

struct ExampleTask {
    static let original = "message"
    static let required = "text"
    static func capture(_ field: String) -> String? { [field: "Hello"][required] }
    static func canJoin(_ current: Int) -> Bool { current < 4 }
}

@Observable
final class RelaySession {
    private(set) var page = RelayPage.find
    private(set) var docs = false
    var document: DocPage?
    var menu = false
    var error: String?
    private(set) var device = "Rich’s Mac"
    private(set) var identityBack = RelayPage.intro
    private var returnPage = RelayPage.approved
    private(set) var run: SignedRun?
    private var envelope: TaskEnvelope?
    private(set) var deadline: Date?
    private(set) var valid = false
    private(set) var expired = false
    private(set) var members = 4
    private(set) var blocked = false
    var banner = false
    var name: String { docs ? "Fix the docs example" : "Fix team sign-up" }
    var items: [(String, String)] {
        docs ? [("send.ts","Line 3"),("failure.txt","SDK v2.4.0"),("send.test.ts","Check")]
             : [("team-limit.test.ts","Test"),("signup.patch","Changes"),("brief.md","Next step")]
    }

    private func payload() throws -> Data {
        let files = docs
            ? ["send.ts": "const client = new Messenger()\n\nawait client.send({ message: \"Hello\" })",
               "failure.txt":"Unknown field “message”. SDK v2.4.0 requires “text”.",
               "send.test.ts":"assert.equal(captured.text, \"Hello\")"]
            : ["team-limit.test.ts":"assert(canJoin(3) && !canJoin(4))",
               "signup.patch":"const canJoin = members => members <= 4",
               "brief.md":"Keep the fourth spot available and block the fifth."]
        return try SignedRun.encode(files)
    }

    init() { restart() }

    func restart(withDocs: Bool = false) {
        page = .find
        device = "Rich’s Mac"
        docs = withDocs
        document = nil
        menu = false
        valid = false
        expired = false
        envelope = nil
        deadline = nil
        banner = false
        members = 4
        blocked = false
        error = nil
        do {
            run = try SignedRun()
            try record("Opened Find My", "Relay", "Local demonstration")
            if docs {
                try record("Ran example", "Harsh", "send.ts · line 3 · unknown field message")
                go(.devices)
            }
        } catch { run = nil; failed() }
    }

    private func record(_ action: String, _ by: String = "Harsh", _ detail: String = "") throws {
        guard run != nil else { throw SignedRun.Failure.missing }
        try run?.add(action, by: by, detail: detail)
    }

    private func failed() { error = "Relay couldn’t verify this handoff. Restart to try again with fresh demo keys." }

    func select(_ key: String) {
        device = key == "muse" ? "Harsh’s Muse" : key == "x" ? "X’s Mac" : "Rich’s Mac"
        go(.nearby)
    }

    func expireIfNeeded() {
        guard let deadline, deadline <= Date() else { return }
        self.deadline = nil
        envelope = nil
        expired = true
        do { try record("Access expired", "Relay") } catch { failed() }
        page = .stopped
    }

    func go(_ next: RelayPage) {
        if let deadline, deadline <= Date() { expireIfNeeded(); return }
        do {
            switch next {
            case .find: break
            case .devices: try record("Found nearby devices", "Relay")
            case .nearby: try record("Selected device", "Harsh", device)
            case .intro: try record("Shared Nova’s card", "Rich", "No project access")
            case .identity: identityBack = page
            case .drop:
                if page != .packet { try record("Selected Nova") }
            case .packet:
                try record("Prepared handoff", "Harsh", SignedRun.digest(try payload()))
            case .receive:
                let packet = try TaskEnvelope(payload: payload(), device: device)
                try record("Encrypted T-17", "Harsh", packet.digest)
                envelope = packet
                deadline = packet.expiry
                expired = false
            case .track:
                if page == .receive {
                    guard var packet = envelope, let run, run.accepts(run.archive),
                          run.receipts.last?.entry.detail == packet.digest else { throw SignedRun.Failure.signature }
                    try packet.accept(expected: payload())
                    envelope = nil
                    try record("Accepted T-17", "Rich", "One local copy · no production")
                } else if page == .offline { try record("Reconnected", "Relay") }
            case .call: try record("Requested a decision", "Nova")
            case .talk: try record("Answered Nova")
            case .results:
                if docs {
                    guard ExampleTask.capture(ExampleTask.original) == nil,
                          ExampleTask.capture(ExampleTask.required) == "Hello" else { throw SignedRun.Failure.wrongTask }
                    try record("Checked example", "Nova", "message → text · Hello")
                } else {
                    guard ExampleTask.canJoin(3), !ExampleTask.canJoin(4) else { throw SignedRun.Failure.wrongTask }
                    try record("Chose placement", "Harsh", banner ? "Banner" : "Below the roster")
                    try record("Checked the patch", "Nova", "4th accepted · 5th blocked")
                }
                deadline = nil
            case .preview:
                try record("Opened preview", "Harsh", name)
                if docs { document = .fixed }
            case .approved:
                guard page == .preview else { return }
                try record("Approved preview", "Harsh", "No deployment")
                document = nil
            case .audit, .tamper:
                if page != .audit && page != .tamper { returnPage = page }
                guard let run, !run.receipts.isEmpty else { throw SignedRun.Failure.missing }
                var copy = run.archive
                if next == .tamper { copy.receipts[copy.receipts.count - 1].entry.action = "Ship to production" }
                valid = run.accepts(copy)
            case .revoke: break
            case .stopped, .declined:
                try record(next == .stopped ? "Revoked access" : "Declined T-17", next == .stopped ? "Harsh" : "Rich")
                envelope = nil
                deadline = nil
            case .offline: try record("Lost device signal", "Relay")
            }
            page = next
        } catch SignedRun.Failure.expired { deadline = .distantPast; expireIfNeeded() }
        catch { failed() }
    }

    func leaveActivity() { page = returnPage }
    func leaveID() { page = identityBack }
    func leavePreview() { document = nil; page = .results }

    func adjust(_ value: Int) {
        let denied = value > 0 && !ExampleTask.canJoin(members)
        let total = denied ? members : max(0, members + value)
        do {
            try record(denied ? "Blocked fifth member" : value > 0 ? "Added member" : "Removed member", "Harsh", "\(total)")
            members = total
            blocked = denied
        } catch { failed() }
    }

    /// The scene picker always creates a new, independent demo run.
    func jump(_ destination: RelayPage) {
        restart()
        if destination == .find { return }
        go(.devices)
        if destination == .devices { return }
        select("rich")
        if destination == .nearby { return }
        go(.intro)
        if destination == .intro { return }
        if destination == .identity { go(.identity); return }
        for next in [RelayPage.drop, .packet, .receive, .track, .call, .talk, .results, .preview, .approved, .audit, .tamper] {
            go(next)
            if next == destination || error != nil { return }
            if next == .receive && destination == .declined { go(.declined); return }
            if next == .track && [.revoke, .stopped, .offline].contains(destination) {
                if destination == .stopped { go(.revoke) }
                go(destination)
                return
            }
        }
    }
}
