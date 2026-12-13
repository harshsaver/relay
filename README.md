# Relay

**AirDrop for work.** Run a broken docs example, drag it onto a teammate’s agent, then try the reviewed fix on the same line.

This repo contains the native SwiftUI iPhone app for Sleigh the Backlog and the [Relay API](backend/README.md), which runs the live handoff through [Vercel Board](https://github.com/vercel/board): a fix agent, an independent reviewer and the owner's approval, each a separate Board task. The [handoff contract](docs/board-handoff.md) describes the plan.

## Try the demo

1. Open `Relay.xcodeproj` in Xcode 26. Select the Relay scheme, your development team and an iPhone running iOS 17 or later. Run the app. It uses system frameworks only.
2. Tap **Docs → Run**. Line 3 passes `message` to the sample Messenger SDK, which expects `text`.
3. Tap **Hand Off → Rich’s Mac → Meet Nova → Add Nova**. Drag the task onto Nova or tap **Review task**.
4. Tap **Send to Nova → Accept & run → View result → Run fix in Docs**. The local check runs again with `text`. Approve the preview.
5. Open **Activity → Alter a copy → Verify original**. The modified copy fails signature verification. You can export the original log.

Starting with **Find Nearby** instead opens the team sign-up example. The ellipsis menu can jump to a scene, including decline, revoke and connection loss. Each jump starts a new demo run.

## Try a live handoff

The same Docs flow can go to a running [Relay API](backend/README.md). Start it, then turn on **Live handoff** in the ellipsis menu and enter the server and your session token. **Hand Off** then signs a real offer for T-17. Rich accepts it from his own session, Nova fixes line 3 in a disposable workspace, a second agent reviews the diff, and **Try the fix** shows the returned line and diff. Approving sends the exact digest the reviewer passed. Nothing is pushed, merged or deployed. The scene picker always runs the offline demo.

## What runs today

| Component | Behavior |
| --- | --- |
| [Discovery](Relay/Discovery.swift) | The map, pins and Nova orb are drawn in SwiftUI. Nearby devices are examples. |
| [Docs](Relay/DocsView.swift) | A local fixture checks the field and expected payload. It sends no message. |
| [Session](Relay/RelaySession.swift) | The phone plays both roles. Acceptance, expiry, revocation, test results and review are local state transitions. |
| [Receipts](Relay/Receipts.swift) | CryptoKit encrypts the packet and signs a hash-linked activity log. Both endpoints and all demo keys live on one phone. |
| [Handoff](Relay/HandoffView.swift) | Agent calls, Board status and Sandbox progress are simulated. No code is published. |
| [Live client](Relay/LiveClient.swift) | In live mode, Docs signs the offer with a Keychain Ed25519 key and follows the Relay API's snapshots. The server decides every step. |
| [Relay API](backend/README.md) | Node and TypeScript. Persists signed offers, plans fix → review → approve on Vercel Board, and runs each step in its own workspace or Vercel Sandbox. |

On iOS 26 the app uses X-Wing hybrid HPKE with AES-GCM and ML-DSA-65 signatures. Earlier supported versions use Curve25519 HPKE with ChaChaPoly and Ed25519 signatures. A run key authenticates this demo’s records. A live backend needs separate authenticated people, registered keys and explicit grants.

## Check the session and cryptography

From the repository root on a Mac with Xcode 26, run the following. The checks use the macOS command-line toolchain and do not start Simulator.

```sh
work="$(mktemp -d)"
xcrun swiftc -j 1 Relay/Receipts.swift Relay/RelaySession.swift Relay/LiveClient.swift Checks/main.swift -o "$work/relay-checks"
"$work/relay-checks"
```

The checks cover the 20 screen states, the Docs flow, team capacity, encrypted packet acceptance, expiry, replay and tamper detection. [RelayUITests](RelayUITests/RelayUITests.swift) is the separate XCUITest walkthrough for a signed test target. `Checks/LiveChecks.swift` runs the live flow against a Relay API (see the [backend README](backend/README.md#live-mode-on-the-iphone)), and `Checks/linux/run.sh` runs both on Linux. The backend's own tests run with `cd backend && npm ci && npm test`.
