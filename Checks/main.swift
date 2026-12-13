import Foundation

let payload = Data("send.ts · line 3".utf8)
var packet = try TaskEnvelope(payload: payload, device: "Rich")
precondition(packet.ciphertext != payload)
try packet.accept(expected: payload)
do { try packet.accept(expected: payload); fatalError("Duplicate accepted") }
catch SignedRun.Failure.missing {}
var old = try TaskEnvelope(payload: payload, device: "Rich", now: Date(timeIntervalSince1970: 0))
do { try old.accept(expected: payload); fatalError("Expired accepted") }
catch SignedRun.Failure.expired {}
var mismatched = try TaskEnvelope(payload: payload, device: "Rich")
do { try mismatched.accept(expected: Data()); fatalError("Mismatched task accepted") }
catch SignedRun.Failure.wrongTask {}
var log = try SignedRun()
try log.add("Prepared task")
try log.add("Encrypted T-17", by: "Relay", detail: packet.digest)
try log.add("Accepted", by: "Rich")
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
var copy = try decoder.decode(SignedRun.Archive.self, from: SignedRun.encode(log.archive))
precondition(log.accepts(copy))
copy.receipts[0].entry.action = "Ship"
precondition(!log.accepts(copy))
copy = log.archive
copy.receipts.removeLast()
precondition(!log.accepts(copy))
print("PASS \(log.algorithm), HPKE, expiry, replay, mismatched task, JSON round trip, alteration, truncation")
let session = RelaySession(backend: DemoBackend(latency: .zero))
for page in RelayPage.allCases {
    await session.jumpNow(page)
    precondition(session.error == nil && session.page == page)
    if page == .audit { precondition(session.valid) }
    if page == .tamper { precondition(!session.valid) }
}
session.restart(withDocs: true)
await session.discoverNow()
precondition(session.page == .devices && session.devices.count == 4)
session.select("rich-muse")
precondition(session.agent.name == "Rich’s agent")
for page in [RelayPage.intro, .drop, .packet, .receive, .track] { session.go(page) }
await session.runChecksNow()
precondition(session.page == .results && session.report?.passed == true)
session.go(.preview)
precondition(session.document == .fixed)
session.go(.approved)
session.go(.audit)
precondition(session.valid && session.deadline == nil)
session.go(.tamper)
precondition(!session.valid)
session.go(.audit)
precondition(session.valid)
await session.jumpNow(.preview)
session.adjust(1)
precondition(session.blocked && session.members == 4)
session.adjust(-1)
session.adjust(1)
precondition(!session.blocked && session.members == 4)
// Late async responses must not resurrect a stopped, revoked or restarted run.
let late = RelaySession(backend: DemoBackend(latency: .milliseconds(50)))
await late.jumpNow(.track)
let pendingAfterRevoke = late.runChecks()
late.go(.revoke)
late.go(.stopped)
await pendingAfterRevoke.value
precondition(late.page == .stopped && late.report == nil && !late.working)
await late.jumpNow(.track)
let pendingAfterRestart = late.runChecks()
late.restart()
await pendingAfterRestart.value
precondition(late.page == .find && late.report == nil && !late.working)
let pendingDiscovery = late.discover()
late.restart()
await pendingDiscovery.value
precondition(late.page == .find && late.devices.isEmpty && !late.searching)
await late.jumpNow(.track)
let shared = late.runChecks()
precondition(late.runChecks() == shared)
await shared.value
precondition(late.page == .results && late.report?.passed == true)
print("PASS all 20 pages, signed docs handoff, original and altered copies, team size rules, late async responses")
