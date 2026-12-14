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

@MainActor
@Observable
final class RelaySession {
    /// Swap for a live implementation; the UI only talks to this.
    let backend: any RelayBackend
    private(set) var page = RelayPage.find
    private(set) var docs = false
    var document: DocPage?
    var menu = false
    var error: String?
    private(set) var devices: [NearbyDevice] = []
    private(set) var selected = DemoBackend.richMuse
    private(set) var searching = false
    private(set) var working = false
    private(set) var report: CheckReport?
    var device: String { selected.name }
    var agent: AgentProfile { selected.agent }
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
    var task: RelayTask { backend.currentTask(docs: docs) }
    var name: String { task.title }
    var items: [(String, String)] { task.files.map { ($0.name, $0.role) } }

    private func payload() throws -> Data {
        try SignedRun.encode(Dictionary(uniqueKeysWithValues: task.files.map { ($0.name, $0.contents) }))
    }

    init(backend: any RelayBackend = DemoBackend()) {
        self.backend = backend
        restart()
    }

    /// Name of the person this phone handed a task to by tapping, while waiting for them to accept.
    var awaiting: String?

    func restart(withDocs: Bool = false) {
        generation &+= 1
        awaiting = nil
        discovery?.cancel(); discovery = nil
        checking?.cancel(); checking = nil
        page = .find
        devices = []
        selected = DemoBackend.richMuse
        searching = false
        working = false
        report = nil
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
                discover()
            }
        } catch { run = nil; failed() }
    }

    private func record(_ action: String, _ by: String = "Harsh", _ detail: String = "") throws {
        guard run != nil else { throw SignedRun.Failure.missing }
        try run?.add(action, by: by, detail: detail)
    }

    private func failed() { error = "Relay couldn’t verify this handoff. Restart to try again with fresh demo keys." }

    /// Bumped on restart so stale async work can't touch a fresh run.
    private var generation = 0

    private var discovery: Task<Void, Never>?
    private var checking: Task<Void, Never>?

    /// Starts discovery once; repeated calls share the in-flight request.
    @discardableResult func discover() -> Task<Void, Never> {
        if let discovery { return discovery }
        let run = generation
        let origin = page
        let task = Task { await performDiscovery(run: run, from: origin); if run == generation { discovery = nil } }
        discovery = task
        return task
    }

    func discoverNow() async { await discover().value }

    /// A response only applies if the run and screen it was requested from are still current.
    private func current(_ run: Int, _ origin: RelayPage) -> Bool { run == generation && page == origin }

    private func performDiscovery(run: Int, from origin: RelayPage) async {
        guard current(run, origin) else { return }
        searching = true
        defer { if run == generation { searching = false } }
        do {
            let found = try await backend.nearbyDevices()
            guard current(run, origin) else { return }
            guard !found.isEmpty else { throw RelayBackendError.noDevices }
            devices = found
            go(.devices)
        } catch {
            guard current(run, origin) else { return }
            self.error = error.localizedDescription
        }
    }

    func select(_ key: String) {
        guard let match = devices.first(where: { $0.id == key }) else { return }
        selected = match
        go(.nearby)
    }

    /// Runs the task's checks once; repeated taps share the in-flight run.
    @discardableResult func runChecks() -> Task<Void, Never> {
        if let checking { return checking }
        let run = generation
        let origin = page
        let task = Task { await performChecks(run: run, from: origin); if run == generation { checking = nil } }
        checking = task
        return task
    }

    func runChecksNow() async { await runChecks().value }

    private func performChecks(run: Int, from origin: RelayPage) async {
        guard current(run, origin) else { return }
        working = true
        defer { if run == generation { working = false } }
        do {
            let result = try await backend.runChecks(for: task, on: selected, banner: banner)
            // Expiry, revoke, decline or leaving the screen while waiting drops the late result.
            guard current(run, origin) else { return }
            report = result
            go(.results)
        } catch {
            guard current(run, origin) else { return }
            self.error = error.localizedDescription
        }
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
            case .intro: try record("Shared agent card", agent.owner, "No project access")
            case .identity: identityBack = page
            case .drop:
                if page != .packet { try record("Selected \(agent.name)") }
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
                    try record("Accepted T-17", agent.owner, "One local copy · no production")
                } else if page == .offline { try record("Reconnected", "Relay") }
            case .call: try record("Requested a decision", agent.name)
            case .talk: try record("Answered \(agent.name)")
            case .results:
                guard let report, report.passed else { throw SignedRun.Failure.wrongTask }
                if !docs { try record("Chose placement", "Harsh", banner ? "Banner" : "Below the roster") }
                try record(docs ? "Checked example" : "Checked the patch", agent.name, report.summary)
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
                try record(next == .stopped ? "Revoked access" : "Declined T-17", next == .stopped ? "Harsh" : agent.owner)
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
    func jump(_ destination: RelayPage) { Task { await jumpNow(destination) } }

    func jumpNow(_ destination: RelayPage, docs: Bool = false) async {
        restart(withDocs: docs)
        if destination == .find { return }
        await discoverNow()
        if destination == .devices || error != nil { return }
        select("rich-muse")
        if destination == .nearby { return }
        go(.intro)
        if destination == .intro { return }
        if destination == .identity { go(.identity); return }
        for next in [RelayPage.drop, .packet, .receive, .track, .call, .talk, .results, .preview, .approved, .audit, .tamper] {
            if next == .results { await runChecksNow() } else { go(next) }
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
