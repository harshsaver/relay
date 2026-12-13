# Relay

**AirDrop for work.** Run a broken docs example, drag it onto a teammate’s agent, then try the reviewed fix on the same line.

This repo contains the native SwiftUI iPhone app for Sleigh the Backlog. [Issue #1](https://github.com/harshsaver/relay/issues/1) tracks the live handoff through [Vercel Board](https://github.com/vercel/board). The backend starting point is the [handoff contract](docs/board-handoff.md).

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

[TapHandoff.swift](Relay/TapHandoff.swift) pairs nearby demo devices automatically. They exchange display names, the sample task title, which phone holds the task, and timing signals. Use sample data only. **Review task** opens a local example. The signed checkpoint, source files and worker results stay on the originating phone. Live transfer and execution are tracked in [issue #1](https://github.com/harshsaver/relay/issues/1).

## What runs today

| Component | Behavior |
| --- | --- |
| [Discovery](Relay/Discovery.swift) | The four map pins are sample devices. The nearby banner reflects a real Multipeer Connectivity session. |
| [Docs](Relay/DocsView.swift) | A local fixture checks the field and expected payload. It sends no message. |
| [Backend interface](Relay/Backend.swift) | `RelayBackend` separates discovery, task contents and checks from the views. `DemoBackend` currently provides all three. |
| [Session](Relay/RelaySession.swift) | The phone plays both roles. Acceptance, expiry, revocation, test results and review are local state transitions. |
| [Receipts](Relay/Receipts.swift) | CryptoKit encrypts the packet and signs a hash-linked activity log. Both endpoints and all demo keys live on one phone. |
| [Handoff](Relay/HandoffView.swift) | Agent calls, Board status and Sandbox progress are simulated. No code is published. |

On iOS 26 the app uses X-Wing hybrid HPKE with AES-GCM and ML-DSA-65 signatures. Earlier supported versions use Curve25519 HPKE with ChaChaPoly and Ed25519 signatures. A run key authenticates this demo’s records. A live backend needs separate authenticated people, registered keys and explicit grants.

## Check the session and cryptography

From the repository root on a Mac with Xcode 26, run the following. The checks use the macOS command-line toolchain and do not start Simulator.

```sh
work="$(mktemp -d)"
xcrun swiftc -j 1 Relay/Receipts.swift Relay/Backend.swift Relay/RelaySession.swift Checks/main.swift -o "$work/relay-checks"
"$work/relay-checks"
```

The checks cover the 20 screen states, the Docs flow, team capacity, encrypted packet acceptance, expiry, replay, tamper detection and stale responses after a revoke or restart. [RelayUITests](RelayUITests/RelayUITests.swift) is the separate XCUITest walkthrough for a signed test target.
