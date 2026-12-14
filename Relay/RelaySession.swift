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

    // Live mode: the Docs example goes to the Relay API and the server decides each step.
    private(set) var liveSettings: LiveSettings
    private(set) var liveSnapshot: HandoffSnapshot?
    private(set) var liveHandoffID: String?
    private(set) var liveBusy = false
    /// True while this run shows a live handoff: set by Send and Resume, cleared by Restart and
    /// the scene picker. Nothing polls, refreshes or revokes a handoff this run doesn't follow.
    private(set) var following = false
    var liveMessage: String?
    private static let handoffKey = "relay.live.handoff"
    var isLive: Bool { liveSettings.enabled && docs }
    /// Changes while a live handoff can still move, so the app polls it.
    var livePollKey: String? {
        guard liveSettings.enabled, following, let id = liveHandoffID, liveSnapshot?.finished != true else { return nil }
        return id
    }

    var task: RelayTask { backend.currentTask(docs: docs) }
    var name: String { task.title }
    var items: [(String, String)] { task.files.map { ($0.name, $0.role) } }

    private func payload() throws -> Data {
        try SignedRun.encode(Dictionary(uniqueKeysWithValues: task.files.map { ($0.name, $0.contents) }))
    }

    init(backend: any RelayBackend = DemoBackend(), live: LiveSettings = .load()) {
        self.backend = backend
        liveSettings = live
        liveHandoffID = UserDefaults.standard.string(forKey: Self.handoffKey)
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
        following = false
        liveSnapshot = nil
        liveMessage = nil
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
        if isLive, interceptLive(next) { return }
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

    /// The scene picker always creates a new, independent demo run, offline.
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

    // MARK: Live mode

    func saveLive(_ settings: LiveSettings) {
        liveSettings = settings
        settings.save()
    }

    private func remember(_ id: String?) {
        liveHandoffID = id
        if let id { UserDefaults.standard.set(id, forKey: Self.handoffKey) }
        else { UserDefaults.standard.removeObject(forKey: Self.handoffKey) }
    }

    /// In live mode these steps ask the Relay API instead of changing local state.
    /// Accepting happens on the recipient's own client, never on this phone.
    private func interceptLive(_ next: RelayPage) -> Bool {
        guard next == .receive || following else { return false }
        switch next {
        case .receive:
            Task { @MainActor in await sendLive() }
        case .stopped where page == .revoke:
            Task { @MainActor in await revokeLive() }
        case .approved:
            Task { @MainActor in await approveLive() }
        case .results:
            guard liveSnapshot?.reviewed == true else {
                liveMessage = "Waiting for the independent review."
                return true
            }
            page = .results
        case .preview:
            guard liveSnapshot?.reviewed == true else { return true }
            do { try record("Opened preview", "Harsh", liveSnapshot?.result?.reviewedDigest ?? "") } catch { failed() }
            page = .preview
            document = .fixed
        case .track where page == .offline:
            page = .track
            Task { @MainActor in await refreshLive() }
        default:
            return false
        }
        return true
    }

    @MainActor func sendLive() async {
        guard !liveBusy else { return }
        liveBusy = true
        liveMessage = "Sending T-17 to the Relay API…"
        defer { liveBusy = false }
        do {
            let snapshot = try await LiveClient(settings: liveSettings).send(settings: liveSettings)
            remember(snapshot.id)
            following = true
            liveSnapshot = nil
            deadline = nil
            liveMessage = nil
            try record("Sent T-17", "Harsh", "Relay API · \(snapshot.id)")
            apply(snapshot, route: true)
        } catch {
            liveMessage = error.localizedDescription
        }
    }

    /// Reads the handoff again. A failed read says so without implying the work stopped.
    @MainActor func refreshLive() async {
        guard liveSettings.enabled, following, let id = liveHandoffID else { return }
        do {
            let snapshot = try await LiveClient(settings: liveSettings).handoff(id)
            if liveMessage?.hasPrefix("Can’t reach Relay") == true { liveMessage = nil }
            apply(snapshot)
        } catch {
            liveMessage = "Can’t reach Relay. \(agent.name) may still be working. " + error.localizedDescription
        }
    }

    /// After a relaunch: the same handoff, by its ID, wherever it stands. At launch, only one
    /// that can still move takes the screen; the Resume button opens a finished one too.
    @MainActor func resumeLive(onlyUnfinished: Bool = false) async {
        guard liveSettings.enabled, let id = liveHandoffID else { return }
        do {
            let snapshot = try await LiveClient(settings: liveSettings).handoff(id)
            if onlyUnfinished && snapshot.finished { return }
            restart(withDocs: true)
            following = true
            try? record("Resumed handoff", "Harsh", id)
            apply(snapshot, route: true)
        } catch {
            liveMessage = "Couldn’t resume \(id). " + error.localizedDescription
        }
    }

    @MainActor func revokeLive() async {
        guard following, let id = liveHandoffID, !liveBusy else { return }
        liveBusy = true
        defer { liveBusy = false }
        do {
            let snapshot = try await LiveClient(settings: liveSettings).revoke(id)
            try? record("Revoked access", "Harsh", id)
            apply(snapshot, route: true)
        } catch {
            liveMessage = error.localizedDescription
        }
    }

    /// Approves the exact revision the reviewer passed. The server refuses any other.
    @MainActor func approveLive() async {
        guard following, let id = liveHandoffID, let snapshot = liveSnapshot, snapshot.reviewed,
              let digest = snapshot.result?.reviewedDigest else {
            liveMessage = "There’s no reviewed revision to approve yet."
            return
        }
        guard !liveBusy else { return }
        liveBusy = true
        defer { liveBusy = false }
        do {
            let approved = try await LiveClient(settings: liveSettings).approve(id, digest: digest)
            try? record("Approved preview", "Harsh", digest + " · No deployment")
            document = nil
            apply(approved, route: true)
        } catch let error as LiveError where error.code == "stale_approval" {
            liveMessage = "The reviewed revision changed. Check it again before approving."
            await refreshLive()
        } catch {
            liveMessage = error.localizedDescription
        }
    }

    /// Shows a snapshot, unless it's older than the one on screen. Finished states move the
    /// screen on their own; the rest only when `route` asks, after a send, resume or decision.
    @MainActor private func apply(_ snapshot: HandoffSnapshot, route: Bool = false) {
        if let current = liveSnapshot, current.id == snapshot.id, current.version > snapshot.version { return }
        let before = liveSnapshot?.state
        liveSnapshot = snapshot
        docs = true
        if before != snapshot.state { try? record("Relay · \(snapshot.state)", "Relay", snapshot.taskIDs) }
        if snapshot.state == "expired" { expired = true }
        let next: RelayPage? = switch snapshot.state {
        case "declined": .declined
        case "expired", "revoked", "stopping": .stopped
        case "approved", "approving": route ? .approved : nil
        case "awaiting_approval": route ? .results : nil
        default: route ? .track : nil
        }
        if let next, next != page {
            if next != .preview { document = nil }
            page = next
        }
    }
}
