# From a failed example to a reviewed change

**Proposed backend contract for [issue #1](https://github.com/harshsaver/relay/issues/1).** Only the local demo exists today. Build one end-to-end path around [T-17](../examples/t17.json). Keep the existing map and review screens.

## The user experience

Harsh runs a broken example on his phone and hands it to Rich’s agent. Rich accepts on a second authenticated client. Harsh can close the app. Rich’s agent proposes a one-line change, another agent tests it, and Harsh returns to the same example to approve the reviewed version. Approval stops at the preview.

The one thing to prove is **continuity across devices**. A new process should be able to resume the real run using only the handoff ID and its own authorized session.

## Division of work

| Owner | Responsibility |
| --- | --- |
| iPhone | Send one offer. Show the actual recipient, scope and expiry. Render server state and the returned diff. Keep the offline demo selectable. |
| Relay API | Authenticate the caller, bind the packet to the intended recipient, persist decisions and task IDs, and enforce the deadline independently of the UI. |
| Vercel Board | Coordinate which worker can act. Keep the task dependency chain, claim state and redacted progress replies visible to the team. |
| Fix worker | Claim only the fix step. Run a Factory Droid in a disposable Vercel Sandbox. Reproduce the failure, edit the example and return the diff and candidate hash. |
| Review worker | Claim the review step using a different worker profile. Rebuild from the pinned source and diff in a clean sandbox. Run the protected checks and return the reviewed hash and verdict. |
| Approval handler | Accept a decision only from the authenticated owner for that reviewed hash. Record it on Board. Never publish, push, merge or deploy the candidate. |

## First pull request

Add a TypeScript service under `backend/` with its own dependencies, lockfile, setup instructions and tests. Use the [Vercel Board SDK](https://github.com/vercel/board) from the server. Configure the linked Vercel project and grant it Board access. Keep Board, Factory and Sandbox credentials off the phone. Use the [Board task reference](https://github.com/vercel/board/blob/main/packages/board/docs/01-board/11-tasks.md) for the SDK and CLI semantics.

1. **Offer.** Use a durable store with a unique offer ID. Bind sender, recipient, agent, source revision, artifact digest, scope and expiry. Obtain identity from the authenticated session. Check the sender’s registered key and the signed offer. Reject an expired offer, a changed digest or an unauthorized actor. Keep code and private artifacts in protected storage. Only post opaque references, hashes and status to Board.
2. **Accept.** Start with an offer in `offered`. Until the recipient accepts it, there must be no runnable task. Decline closes the offer. On acceptance, persist an intent to create exactly one Board plan. Use `team.tasks.createMany` with the dependencies in [the sample plan](../examples/board-plan.json), a stable idempotency key per accepted version, and a saved mapping from handoff ID to Board IDs. If a process crashes between writes, retry the same plan, then reconcile before starting workers.
3. **Fix.** A worker claims the ready fix task. Renew using the actual lease. Keep claim tokens inside the worker. Post a short progress reply. Complete only after validating the active grant and storing an immutable candidate. The protected test must remain outside the editable files.
4. **Review.** A second worker claims the dependent review task. Check that the diff only changes the allowed example. The original must fail, the patch must capture `Hello`, and a valid field carrying `Later` must fail. Attach the candidate digest and review verdict to the handoff. A failed review cannot advance to approval.
5. **Approve.** Reserve the final task for the approval handler. The handler waits for a real owner decision. The client submits the exact reviewed digest. Reject stale approvals. A changed candidate requires another review. Write the decision once and complete that task. Ending sandbox access after testing does not publish anything.
6. **Stop safely.** Revoke or expire a grant during execution, fence further results, cancel outstanding Board work as its owner, and stop the sandbox. Report `stopping` until confirmed. After a lost lease, discard late writes from that claim. Surface offline or stale status without implying work has stopped.

The [JSON plan](../examples/board-plan.json) uses illustrative profiles under a single Board owner. Map them to authorized profiles in the linked team. Create a unique channel or correlation label for each handoff. A human-readable ticket like T-17 is never the idempotency key.

## HTTP surface

These are proposed Relay routes, separate from the Board API. Every request needs an authenticated session. Return the current handoff snapshot on mutations.

| Method and route | Caller and effect |
| --- | --- |
| `POST /v1/handoffs` | Sender offers a signed checkpoint. Same ID and content returns the existing snapshot. Reusing the ID for different content returns 409. |
| `POST /v1/handoffs/{id}/decision` | Intended recipient accepts or declines. A duplicate decision is safe. |
| `GET /v1/handoffs/{id}` | Either participant can resume after relaunch. Return state, monotonic version, step, deadline, Board IDs and authorized result data. Polling is enough for the demo. |
| `POST /v1/handoffs/{id}/revoke` | Sender cancels active work. Make the request idempotent. |
| `POST /v1/handoffs/{id}/approve` | Owner approves the exact reviewed digest once. Return 409 on a stale revision. |

A snapshot while the reviewer works might look like this.

```json
{
  "id": "offer_01",
  "version": 7,
  "state": "reviewing",
  "step": "review",
  "expiresAt": "2026-12-13T23:20:00Z",
  "tasks": { "fix": "812", "review": "814", "approve": "816" },
  "result": null
}
```

When ready, return a result with `sourceRevision`, `candidateDigest`, `reviewedDigest`, `diff`, `checks` and a short-lived authorized preview URL if needed. Suppress older snapshots. Bind every result to the accepted offer and active worker claim. A retry or relaunch must never start an extra plan.

## iOS integration boundary

- Start with [RelayBackend](../Relay/Backend.swift). Implement `LiveBackend` alongside `DemoBackend` and inject it through `RelaySession(backend:)`. The existing protocol covers discovery, task construction and checks. Add offer, decision, status, revoke and approve operations, or inject a companion handoff client. Carry a server-issued ID across these calls. Use stable agent IDs for routing and the selected owner's name for display.
- [RelaySession.swift](../Relay/RelaySession.swift) advances local state through `go(_:)`. In live mode, create the offer when the sender taps Send. Start work only after the recipient accepts. Fetching results must resume that run. Keep Revoke available while work is pending. Persist the handoff ID and highest applied snapshot version. Use waiting, retry and terminal states to reflect the server response.
- [DocsView.swift](../Relay/DocsView.swift) currently swaps a field based on a Boolean. In live mode display and test the returned revision. Do not turn a local Boolean into proof that the reviewer passed.
- [Receipts.swift](../Relay/Receipts.swift) keeps the recipient key and decryption closure on the phone. This is a local demonstration. A real encrypted transfer needs a registered recipient key, a portable envelope, explicit recipient authorization for the sandbox and a verified receipt. Until then use only the public fixture and label the live transport accurately. Never upload demo private keys.
- [Actions.swift](../Relay/Actions.swift) and [HandoffView.swift](../Relay/HandoffView.swift) own the buttons and presentation. A separate signed-in browser or CLI can be the recipient during the hackathon.

## Proof to include in the PR

Link one real Board run with separate fix and review claims. Show the sender closing and reopening the app, the receiver accepting, the reviewed diff appearing on the original line, and the owner approving it. Include a negative run for cancellation or lost lease. Show the commands and test results without credentials, claim tokens or private artifacts.
