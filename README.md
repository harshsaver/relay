# Relay

**AirDrop for work.** Run a broken docs example, drag it onto a teammate’s agent, then try the reviewed fix on the same line.

This repo contains the native SwiftUI iPhone app for Sleigh the Backlog and the [Relay API](backend/README.md), which runs the live handoff through [Vercel Board](https://github.com/vercel/board): a fix agent, an independent reviewer and the owner's approval, each a separate Board task. The [handoff contract](docs/board-handoff.md) describes the plan.

## Original browser prototypes

The [prototype directory](prototype/) contains the [Mac](prototype/dist/Relay-Prototype.html), [240 × 240 Muse Charm concept](prototype/dist/Relay-ESP32.html) and [phone](prototype/dist/RelayPhone.html) previews. Download an HTML file and open it locally. The prototypes preserve the original visual design and demo names. They are separate from the SwiftUI app.

## Try the demo

1. Open `Relay.xcodeproj` in Xcode 26. Select the Relay scheme, your development team and an iPhone running iOS 17 or later. Run the app. It uses system frameworks only.
2. Tap **Docs → Run**. Line 3 passes `message` to the sample Messenger SDK, which expects `text`.
3. Tap **Hand Off → Rich’s Muse → Ask for help**. Drag the task onto the orb or tap **Review task**.
4. Tap **Send to Rich’s agent → Accept & run → View result → Run fix in Docs**. The local check runs again with `text`. Approve the preview.
5. Open **Activity → Alter a copy → Verify original**. The modified copy fails signature verification. You can export the original log.

Starting with **Find Nearby** instead opens the team sign-up example. The ellipsis menu can jump to a scene, including decline, revoke and connection loss. Each jump starts a new demo run.

## Try the two-phone tap

1. Open Relay on both iPhones and allow local network access. In the ellipsis menu, set **This phone belongs to** to a different person on each phone.
2. Leave the receiver on Find My. On the sender, select a device and tap **Ask for help**. Wait for each phone to show the nearby banner.
3. Gently touch the tops of the phones together, or long-press the nearby banner to trigger the same effect. The receiver can choose **Review task** or **Not now**.

[TapHandoff.swift](Relay/TapHandoff.swift) pairs nearby demo devices automatically. They exchange display names, the sample task title, which phone holds the task, and timing signals. Use sample data only. **Review task** opens a local example. The signed checkpoint, source files and worker results stay on the originating phone. The tap carries no task contents. A live handoff goes through the Relay API instead.

## Try a live handoff

The same Docs flow can go to a running [Relay API](backend/README.md). Start it, then turn on **Live handoff** in the ellipsis menu and enter the server and your session token. **Hand Off** then signs a real offer for T-17. Rich accepts it from his own session, Rich’s agent fixes line 3 in a disposable workspace, a second agent reviews the diff, and **Try the fix** shows the returned line and diff. Approving sends the exact digest the reviewer passed. Nothing is pushed, merged or deployed. The scene picker always runs the offline demo.

## Demo mode and live mode

The app starts in demo mode. Demo mode needs no server, account or network, and the scene picker always uses it. Live mode is one switch in the ellipsis menu. It needs a running Relay API. Turn the switch off to go back to the offline demo. You don't need a new build.

[Backend.swift](Relay/Backend.swift) defines the boundary. `RelaySession(backend:live:)` takes any `RelayBackend` for discovery, task contents and checks. It also takes the live settings, which send the Docs handoff to the Relay API.

The `demo-stable` tag marks the build used for the two-phone demo, before the live backend merged. To install it:

```sh
git checkout demo-stable
```

Then build and run it from Xcode.

## Install from TestFlight

Internal testers on the team's App Store Connect account can install **Relay - hackathon26** from TestFlight. There's no public link yet. External testing needs Beta App Review first.

## Enterprise

The ellipsis menu opens **Enterprise**, which lists the controls the app already runs and labels the rest by plan or status.

## What runs today

| Component | Behavior |
| --- | --- |
| [Discovery](Relay/Discovery.swift) | The four map pins are sample devices. The nearby banner reflects a real Multipeer Connectivity session. |
| [Tap handoff](Relay/TapHandoff.swift) | Multipeer Connectivity and Core Motion pair two phones, play the handoff effect and keep both screens in step. |
| [Enterprise](Relay/EnterpriseView.swift) | Lists the security controls the app runs and the enterprise features by plan or status. |
| [Docs](Relay/DocsView.swift) | A local fixture checks the field and expected payload. It sends no message. |
| [Backend interface](Relay/Backend.swift) | `RelayBackend` separates discovery, task contents and checks from the views. `DemoBackend` provides all three in demo mode. |
| [Session](Relay/RelaySession.swift) | In demo mode, the phone plays both roles. Acceptance, expiry, revocation, test results and review are local state transitions. |
| [Receipts](Relay/Receipts.swift) | CryptoKit encrypts the packet and signs a hash-linked activity log. Both endpoints and all demo keys live on one phone. |
| [Handoff](Relay/HandoffView.swift) | Agent calls, Board status and Sandbox progress are simulated. No code is published. |
| [Live client](Relay/LiveClient.swift) | In live mode, Docs signs the offer with a Keychain Ed25519 key and follows the Relay API's snapshots. The server decides every step. |
| [Relay API](backend/README.md) | Node and TypeScript. Persists signed offers, plans fix → review → approve on Vercel Board, and runs each step in its own workspace or Vercel Sandbox. |

On iOS 26 the app uses X-Wing hybrid HPKE with AES-GCM and ML-DSA-65 signatures. Earlier supported versions use Curve25519 HPKE with ChaChaPoly and Ed25519 signatures. A run key authenticates this demo’s records. A live backend needs separate authenticated people, registered keys and explicit grants.

## Check the session and cryptography

From the repository root on a Mac with Xcode 26, run the following. The checks use the macOS command-line toolchain and do not start Simulator.

```sh
work="$(mktemp -d)"
xcrun swiftc -j 1 Relay/Receipts.swift Relay/Backend.swift Relay/RelaySession.swift Relay/LiveClient.swift Checks/main.swift -o "$work/relay-checks"
"$work/relay-checks"
```

The checks cover the 20 screen states, the Docs flow, team capacity, encrypted packet acceptance, expiry, replay, tamper detection and stale responses after a revoke or restart. [RelayUITests](RelayUITests/RelayUITests.swift) is the separate XCUITest walkthrough for a signed test target. `Checks/LiveChecks.swift` runs the live flow against a Relay API (see the [backend README](backend/README.md#live-mode-on-the-iphone)), and `Checks/linux/run.sh` runs both on Linux. The backend's own tests run with `cd backend && npm ci && npm test`.
