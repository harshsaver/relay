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
let session = RelaySession()
for page in RelayPage.allCases {
    session.jump(page)
    precondition(session.error == nil && session.page == page)
    if page == .audit { precondition(session.valid) }
    if page == .tamper { precondition(!session.valid) }
}
session.restart(withDocs: true)
session.select("rich")
for page in [RelayPage.intro, .drop, .packet, .receive, .track, .results, .preview] { session.go(page) }
precondition(session.document == .fixed)
session.go(.approved)
session.go(.audit)
precondition(session.valid && session.deadline == nil)
session.go(.tamper)
precondition(!session.valid)
session.go(.audit)
precondition(session.valid)
session.jump(.preview)
session.adjust(1)
precondition(session.blocked && session.members == 4)
session.adjust(-1)
session.adjust(1)
precondition(!session.blocked && session.members == 4)
print("PASS all 20 pages, signed docs handoff, original and altered copies, team size rules")
