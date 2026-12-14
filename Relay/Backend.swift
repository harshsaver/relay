import Foundation

// MARK: - Backend seam
//
// The UI talks only to `RelayBackend`. `DemoBackend` is a local, offline implementation
// so the app works end to end today. To ship the real product, implement `RelayBackend`
// against real nearby discovery, task transport and sandbox runs, then inject it:
//
//     RelaySession(backend: LiveBackend())
//
// Nothing in the views needs to change.

/// The person-facing identity of an AI agent shared by a nearby device owner.
struct AgentProfile: Hashable, Sendable {
    let id: String
    /// Short owner name, e.g. "Rich".
    let owner: String
    /// Full owner name shown on the identity card, e.g. "Rich Lira".
    let ownerFullName: String
    /// What the agent runs on, e.g. "Factory Droid".
    let runtime: String
    /// The Factory Environment the agent's Droid starts from, when it is a Factory Droid.
    var environment: FactoryEnvironment? = nil
    /// What first-time users see: "Rich’s agent".
    var name: String { "\(owner)’s agent" }
}

/// A Factory Environment: a saved development environment (repositories plus setup commands) that
/// Factory builds into a snapshot. Each Droid session starts its own instance from the last
/// successful build, so work in one instance never changes the baseline or another Droid's files.
struct FactoryEnvironment: Hashable, Sendable {
    let name: String
    let repository: String
    let setup: String
    /// Build status in Factory. Only a Ready Environment can launch a session.
    let status: String
    /// `droid exec` autonomy for the fix. Low allows project file edits only: no installs, no git writes, no deploys.
    let autonomy: String
    /// Toolchain the setup installs, and when the active build last succeeded.
    var tools: String = ""
    var lastBuild: String = ""
}

/// One step of the handoff's plan on Vercel Board. Each step is a Board task, claimed by the named
/// worker profile; review needs fix, approval needs review, and approval is held for the owner.
struct BoardStep: Hashable, Sendable {
    let key: String
    let profile: String
    let summary: String
}

/// A device nearby that is sharing an agent.
struct NearbyDevice: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable { case laptop, tablet, phone }
    let id: String
    let name: String
    let kind: Kind
    let agent: AgentProfile
}

/// One file packed into a handoff.
struct TaskFile: Hashable, Sendable {
    let name: String
    /// Short role label shown in the review list, e.g. "Line 3" or "Test".
    let role: String
    let contents: String
}

/// The work being handed to another person’s agent.
struct RelayTask: Hashable, Sendable {
    let id: String
    let title: String
    /// Where the task came from, e.g. "Docs That Run" or "Vercel Board".
    let source: String
    let files: [TaskFile]
    /// What the agent may do, as the recipient sees it before accepting.
    var scope: String = ""
    /// The Vercel Board channel the plan is posted in, and its tasks in order.
    var channel: String = "relay"
    var plan: [BoardStep] = RelayTask.boardPlan
}

extension RelayTask {
    /// Mirrors examples/board-plan.json, which the Relay API posts to Vercel Board.
    static let boardPlan = [
        BoardStep(key: "fix", profile: "relay-fix", summary: "Fix on a fresh copy"),
        BoardStep(key: "review", profile: "relay-review", summary: "Independent review"),
        BoardStep(key: "approve", profile: "relay-approval", summary: "Owner approves"),
    ]
}

/// Outcome of running a task’s checks.
struct CheckReport: Hashable, Sendable {
    struct Line: Hashable, Sendable {
        let label: String
        let value: String
        let passed: Bool
    }
    let passed: Bool
    /// One-line summary stored in the signed activity log.
    let summary: String
    let lines: [Line]
}

enum RelayBackendError: LocalizedError {
    case noDevices, checksFailed(String)
    var errorDescription: String? {
        switch self {
        case .noDevices: "No nearby devices are sharing agents right now."
        case .checksFailed(let why): "The checks didn’t pass: \(why)"
        }
    }
}

/// Everything the app needs from the outside world.
protocol RelayBackend: Sendable {
    /// Devices near this phone that are sharing agents.
    func nearbyDevices() async throws -> [NearbyDevice]
    /// The task the user is about to hand off.
    func currentTask(docs: Bool) -> RelayTask
    /// Run the task’s checks in the recipient’s sandbox and report back.
    /// `banner` is the placement decision the user made on the agent call.
    func runChecks(for task: RelayTask, on device: NearbyDevice, banner: Bool) async throws -> CheckReport
}

// MARK: - Local demo implementation

/// Offline, deterministic backend. Discovery and sandbox timing are simulated;
/// the checks themselves run for real against `ExampleTask`.
struct DemoBackend: RelayBackend {
    var latency: Duration = .milliseconds(700)

    /// Sample Environment for the demo. The live Relay API runs `droid exec --auto low` in a fresh Vercel Sandbox instead.
    static let docsEnvironment = FactoryEnvironment(name: "messenger-docs", repository: "acme/messenger-docs",
                                                    setup: "npm ci", status: "Ready", autonomy: "Low · edits files only",
                                                    tools: "Node 22 · npm", lastBuild: "2 hours ago")
    static let richAgent = AgentProfile(id: "agent-rich", owner: "Rich", ownerFullName: "Rich Lira", runtime: "Factory Droid",
                                        environment: docsEnvironment)
    static let harshAgent = AgentProfile(id: "agent-harsh", owner: "Harsh", ownerFullName: "Harsh", runtime: "Coding agent")
    static let jeffAgent = AgentProfile(id: "agent-jeff", owner: "Jeff", ownerFullName: "Jeff", runtime: "Coding agent")

    static let richMuse = NearbyDevice(id: "rich-muse", name: "Rich’s Muse", kind: .tablet, agent: richAgent)
    static let harshMacBook = NearbyDevice(id: "harsh-macbook", name: "Harsh’s MacBook", kind: .laptop, agent: harshAgent)
    static let jeffIPhone = NearbyDevice(id: "jeff-iphone", name: "Jeff’s iPhone", kind: .phone, agent: jeffAgent)
    static let richIPhone = NearbyDevice(id: "rich-iphone", name: "Rich’s iPhone", kind: .phone, agent: richAgent)
    static let devices = [richMuse, harshMacBook, jeffIPhone, richIPhone]

    func nearbyDevices() async throws -> [NearbyDevice] {
        try await Task.sleep(for: latency)
        return Self.devices
    }

    func currentTask(docs: Bool) -> RelayTask {
        docs
        ? RelayTask(id: "T-17", title: "Fix the docs example", source: "Docs That Run", files: [
            TaskFile(name: "send.ts", role: "Line 3", contents: "const client = new Messenger()\n\nawait client.send({ message: \"Hello\" })"),
            TaskFile(name: "failure.txt", role: "SDK v2.4.0", contents: "Unknown field “message”. SDK v2.4.0 requires “text”."),
            TaskFile(name: "send.test.ts", role: "Check", contents: "assert.equal(captured.text, \"Hello\")"),
        ], scope: "Edit send.ts, line 3 only · No production · 10 min")
        : RelayTask(id: "T-17", title: "Fix team sign-up", source: "Vercel Board", files: [
            TaskFile(name: "team-limit.test.ts", role: "Test", contents: "assert(canJoin(3) && !canJoin(4))"),
            TaskFile(name: "signup.patch", role: "Changes", contents: "const canJoin = members => members <= 4"),
            TaskFile(name: "brief.md", role: "Next step", contents: "Keep the fourth spot available and block the fifth."),
        ], scope: "Edit sign-up code and tests · No production · 10 min")
    }

    func runChecks(for task: RelayTask, on device: NearbyDevice, banner: Bool) async throws -> CheckReport {
        try await Task.sleep(for: latency)
        if task.source == "Docs That Run" {
            let rejectsOld = ExampleTask.capture(ExampleTask.original) == nil
            let acceptsNew = ExampleTask.capture(ExampleTask.required) == "Hello"
            guard rejectsOld && acceptsNew else { throw RelayBackendError.checksFailed("send.ts still uses “message”.") }
            return CheckReport(passed: true, summary: "message → text · Hello", lines: [
                .init(label: ExampleTask.original, value: "Unknown field", passed: false),
                .init(label: ExampleTask.required, value: "Recognized", passed: true),
            ])
        }
        let fourth = ExampleTask.canJoin(3)
        let fifthBlocked = !ExampleTask.canJoin(4)
        guard fourth && fifthBlocked else { throw RelayBackendError.checksFailed("the team limit is off by one.") }
        return CheckReport(passed: true, summary: "4th accepted · 5th blocked", lines: [
            .init(label: "4 people", value: "Accepted", passed: true),
            .init(label: "5th person", value: "Blocked", passed: true),
        ])
    }
}
