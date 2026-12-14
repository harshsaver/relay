// End-to-end check of live mode: LiveClient and RelaySession against a running Relay API.
// Run from the repository root with RELAY_URL, HARSH_TOKEN and RICH_TOKEN (see backend/README.md).
// It plays Harsh through the app code, and Rich through plain HTTP. Not part of the app.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

func env(_ name: String) -> String { ProcessInfo.processInfo.environment[name] ?? { fatalError("missing \(name)") }() }
func check(_ ok: Bool, _ what: String, file: StaticString = #file, line: UInt = #line) {
    guard ok else { fatalError("FAIL \(what)", file: file, line: line) }
    print("  ok  \(what)")
}

/// The recipient's side, which the app never plays: accepting or declining from Rich's own session.
func decide(_ id: String, _ decision: String) async throws {
    var request = URLRequest(url: URL(string: env("RELAY_URL"))!.appendingPathComponent("v1/handoffs/\(id)/decision"))
    request.httpMethod = "POST"
    request.setValue("Bearer \(env("RICH_TOKEN"))", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: ["decision": decision])
    let (_, response) = try await URLSession.shared.data(for: request)
    precondition((response as! HTTPURLResponse).statusCode == 200, "decision \(decision) refused")
}

@MainActor func until(_ what: String, seconds: Double = 60, _ condition: () -> Bool, refresh session: RelaySession? = nil) async {
    let end = Date().addingTimeInterval(seconds)
    while !condition() {
        guard Date() < end else { fatalError("timed out waiting for \(what)") }
        if let session { await session.refreshLive() }
        try? await Task.sleep(for: .milliseconds(300))
    }
}

@main struct LiveChecks {
    @MainActor static func main() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("Fixture and offer text")
        let file = try Data(contentsOf: URL(fileURLWithPath: "examples/t17.json"))
        check(Data(T17Fixture.json.utf8) == file, "T17Fixture.json is byte-for-byte examples/t17.json")
        let parsed = try JSONSerialization.jsonObject(with: file) as! [String: Any]
        check(T17Fixture.source == parsed["source"] as? String, "T17Fixture.source is the fixture's source")
        let text = PendingOffer.text(id: "offer_x", sender: "harsh", recipient: "rich", agent: "nova", expiresAt: "2026-12-13T23:00:00Z")
        check(text.hasPrefix("relay-offer-v1\nid=offer_x\nsender=harsh\nrecipient=rich\nagent=nova\nticket=T-17\n"), "offer text starts with the fields the server signs")

        let settings = LiveSettings(enabled: true, server: env("RELAY_URL"), recipient: "rich", agent: "nova")
        LiveSecrets.token = env("HARSH_TOKEN")
        check(settings.url != nil, "loopback http is accepted for the Simulator")
        check(LiveSettings(enabled: true, server: "http://relay.example.com", recipient: "rich", agent: "nova").url == nil, "plain http to a remote host is refused")

        print("Send, review, approve")
        let session = RelaySession(live: settings)
        session.restart(withDocs: true)
        check(session.isLive, "Docs in live mode")
        for page in [RelayPage.intro, .drop, .packet] { session.go(page) }
        session.go(.receive)
        await until("the offer", { session.liveSnapshot != nil })
        let id = session.liveSnapshot!.id
        check(session.liveSnapshot!.state == "offered" && session.page == .track, "Hand Off sent a signed offer; the phone tracks it (\(id))")
        session.go(.results)
        check(session.page == .track && session.liveMessage != nil, "View result waits for the review")
        try await decide(id, "accept")
        await until("the review", { session.liveSnapshot?.reviewed == true }, refresh: session)
        let snapshot = session.liveSnapshot!
        check(snapshot.board.tasks?.count == 3, "three Board tasks: \(snapshot.taskIDs)")
        let result = snapshot.result!
        check(result.field == "text" && result.returnedLine == "await client.send({ text: \"Hello\" })", "returned line 3 reads { text: \"Hello\" }")
        check(result.diffRows.map(\.added) == [false, true] && result.diffRows[0].text.contains("message"), "diff rows: − message, + text")
        check(result.reviewerPassed && (result.checks.review?.count ?? 0) >= 8, "reviewer passed \(result.checks.review?.count ?? 0) protected checks")
        session.go(.results)
        check(session.page == .results, "View result opens once reviewed")
        session.go(.preview)
        check(session.page == .preview && session.document == .fixed, "Try the fix opens Docs on the reviewed revision")
        session.go(.approved)
        await until("approval", { session.liveSnapshot?.state == "approved" })
        check(session.page == .approved && session.liveSnapshot?.approval?.digest == result.reviewedDigest, "approved the exact reviewed digest")

        let approvedVersion = session.liveSnapshot!.version

        print("The scene picker leaves the live handoff alone")
        session.jump(.find)
        await session.refreshLive()
        check(session.page == .find && !session.docs && session.livePollKey == nil, "after a jump, polling stops and the page stays")
        session.restart(withDocs: true)
        await session.refreshLive()
        check(session.page != .approved && session.liveSnapshot == nil, "after a restart, the old handoff doesn't come back")

        print("Relaunch resumes by ID")
        let reopened = RelaySession(live: settings)
        check(reopened.liveHandoffID == id, "the handoff ID survives a relaunch")
        await reopened.resumeLive()
        check(reopened.page == .approved && reopened.liveSnapshot?.version == approvedVersion, "resume shows the same handoff, same version")

        print("Revoke while Rich’s agent works")
        let revoking = RelaySession(live: settings)
        revoking.restart(withDocs: true)
        for page in [RelayPage.intro, .drop, .packet] { revoking.go(page) }
        revoking.go(.receive)
        await until("the second offer", { revoking.liveSnapshot != nil && revoking.liveSnapshot?.id != id })
        try await decide(revoking.liveSnapshot!.id, "accept")
        await until("work to start", { ["accepted", "fixing", "reviewing"].contains(revoking.liveSnapshot?.state ?? "") }, refresh: revoking)
        revoking.go(.revoke)
        revoking.go(.stopped)
        await until("revoke", { ["stopping", "revoked"].contains(revoking.liveSnapshot?.state ?? "") })
        check(revoking.page == .stopped, "Revoke asks the server and shows Stopped")
        await until("the stop to finish", { revoking.liveSnapshot?.state == "revoked" }, refresh: revoking)
        check(revoking.liveSnapshot?.approval == nil, "revoked: nothing approved, \(revoking.liveSnapshot!.taskIDs)")

        print("Decline")
        let declining = RelaySession(live: settings)
        declining.restart(withDocs: true)
        for page in [RelayPage.intro, .drop, .packet] { declining.go(page) }
        declining.go(.receive)
        await until("the third offer", { declining.liveSnapshot != nil && ![id, revoking.liveSnapshot!.id].contains(declining.liveSnapshot!.id) })
        try await decide(declining.liveSnapshot!.id, "decline")
        await until("the decline", { declining.page == .declined }, refresh: declining)
        check(declining.liveSnapshot?.board.tasks == nil, "declined: no Board tasks were created")

        declining.restart(withDocs: true)
        await declining.refreshLive()
        check(declining.page != .declined, "after Restart, a declined handoff doesn't take the screen back")
        await declining.resumeLive()
        check(declining.page == .declined, "Resume brings it back on purpose")
        let launched = RelaySession(live: settings)
        await launched.resumeLive(onlyUnfinished: true)
        check(launched.page == .find && !launched.following, "at launch, a finished handoff doesn't take the screen")

        print("Approve is refused without a reviewed revision")
        declining.go(.approved)
        await until("the refusal", { declining.liveMessage != nil })
        check(declining.page == .declined && declining.liveSnapshot?.approval == nil, "Approve does nothing on a declined handoff")

        print("PASS live mode: send, review, approve, resume, revoke, decline")
    }
}
