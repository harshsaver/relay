# Relay

**AirDrop for work.** Touch your phone to a teammate’s, and the task you’re stuck on goes to their agent. A Factory Droid fixes it on a fresh copy, a second agent reviews the change on Vercel Board, and you approve the exact revision that passed.

Relay is a native SwiftUI iPhone app and the [Relay API](backend/README.md), built for Sleigh the Backlog. Every handoff runs as a three-step plan on [Vercel Board](https://vercel.com/docs/board): **fix → independent review → owner approval**. Each step is its own Board task, claimed by its own worker profile. The [handoff contract](docs/board-handoff.md) describes the plan.

## How a handoff works

1. **Find help nearby.** Relay shows nearby teammates and the agents they share. Touch the tops of two iPhones together to hand off. Multipeer Connectivity pairs the phones and Core Motion detects the bump.
2. **Send a signed, encrypted task.** The task travels as a sealed packet with a scope: which file and lines the agent may edit, no production access, and a 10-minute window. On iOS 26 it uses post-quantum X-Wing HPKE and ML-DSA-65 signatures.
3. **The owner accepts.** Nothing is shared until the recipient says yes, from their own phone.
4. **A Factory Droid fixes it on a fresh copy.** The fix runs headless (`droid exec --auto low`), so the Droid can edit project files and nothing else. It starts from a clean baseline: a Factory Environment snapshot, or a fresh Vercel Sandbox in the Relay API.
5. **A second agent reviews it.** The review task waits on the fix. It checks the candidate on a fresh copy against the protected test and the allowed diff.
6. **You approve that exact revision.** The approval task is held on Board for the owner. Approving sends the digest the reviewer passed, so a change made after review can’t be approved. Nothing is pushed, merged or deployed.
7. **Every step is in a signed log.** The activity log is hash-linked and signed. A tampered copy fails verification.

## In the app

| Screen | What it shows |
| --- | --- |
| [Find My Agent](Relay/Discovery.swift) | Nearby devices and whose agent each one shares: Rich’s Muse, Harsh’s MacBook, Jeff’s iPhone and Rich’s iPhone. |
| [Tap handoff](Relay/TapHandoff.swift) | The “nearby” banner, the impact effect, haptics and sound. Both phones stay in step after the tap: the sender follows the receiver’s accept, results or decline. |
| [About the agent](Relay/HandoffView.swift) | Who owns it, where it lives, that it runs as a Factory Droid, and its Factory Environment. |
| [Factory Environment](Relay/EnvironmentSheet.swift) | The snapshot the Droid starts from: repository, setup, tools and build status. Also shows the fresh instance for this task and its autonomy and scope. |
| [Accept task?](Relay/HandoffView.swift) | The sender, the task, what the agent may change, where it runs, and the time left on the grant. |
| [Tracking](Relay/HandoffView.swift) | The run’s progress and the plan on Vercel Board, with each task’s state: claimed, waiting or completed. |
| [Docs That Run](Relay/DocsView.swift) | A broken SDK example you can run, hand off, and then run again with the reviewed fix. |
| [Enterprise](Relay/EnterpriseView.swift) | The controls the app enforces today, and the enterprise plan: SAML SSO, SCIM, SIEM export, BYOK, data residency and SOC 2. |

## Run it

1. Open `Relay.xcodeproj` in Xcode 26, select the Relay scheme and your team, and run it on an iPhone with iOS 17 or later. The app uses Apple frameworks only, with no third-party packages.
2. Tap **Docs → Run**. Line 3 passes `message` to the Messenger SDK, which expects `text`.
3. Tap **Hand Off → Rich’s Muse → Ask for help**, and send the task to Rich’s agent.
4. Tap **Accept & run → View result → Run fix in Docs**. The check passes with `text`. Approve the preview.
5. Open **Activity → Alter a copy → Verify original** to see tamper detection.

The ellipsis menu jumps to any scene, including decline, revoke and connection loss.

### Two phones

1. Install Relay on two iPhones and allow local network access. In the ellipsis menu, set **This phone belongs to** to a different person on each.
2. Leave one phone on Find My. On the other, open **Docs → Run → Hand Off**.
3. When the nearby banner appears, touch the tops of the phones together. The receiver taps **Review task**, and the sender’s phone follows along.

**Stage mode**, which is on by default in the ellipsis menu, keeps the banner ready, and a bump or a long-press on the banner hands off right away. Use it in rooms where the local network is crowded.

### Live mode

Turn on **Live handoff** in the ellipsis menu and enter the Relay API’s address and your session token. **Hand Off** then signs a real offer. Rich accepts from his own session, the Relay API plans the three tasks on Vercel Board, Rich’s agent fixes line 3 on a disposable copy, and a second agent reviews the diff. **Try the fix** shows the returned line and diff. See the [backend README](backend/README.md) to run the API against your team’s board.

### TestFlight

Team members can install **Relay - hackathon26** from TestFlight as internal testers.

## Architecture

| Component | Role |
| --- | --- |
| [Backend interface](Relay/Backend.swift) | `RelayBackend` separates discovery, task contents and checks from the views. `DemoBackend` runs the full flow on the device with no network. |
| [Session](Relay/RelaySession.swift) | The handoff’s state machine: offer, accept, expiry, revoke, results and approval. |
| [Receipts](Relay/Receipts.swift) | CryptoKit packet encryption and a signed, hash-linked activity log. |
| [Live client](Relay/LiveClient.swift) | Signs offers with a Keychain Ed25519 key and follows the Relay API’s snapshots. The server decides every step. |
| [Relay API](backend/README.md) | Node and TypeScript. Persists signed offers, plans fix → review → approve on Vercel Board, and runs each step as a Factory Droid in a fresh Vercel Sandbox or local workspace. |

Without a Relay API, the app runs the same flow on the device. Devices, agent calls and Board progress come from `DemoBackend`, and the Docs check runs for real.

## Checks

From the repository root on a Mac with Xcode 26:

```sh
work="$(mktemp -d)"
xcrun swiftc -j 1 Relay/Receipts.swift Relay/Backend.swift Relay/RelaySession.swift Relay/LiveClient.swift Checks/main.swift -o "$work/relay-checks"
"$work/relay-checks"
```

They cover all 20 screen states, the Docs flow, team capacity, encrypted packet acceptance, expiry, replay, tamper detection and stale responses after a revoke or restart. `Checks/LiveChecks.swift` runs the live flow against a Relay API, and `Checks/linux/run.sh` runs both on Linux. Run the backend’s tests with `cd backend && npm ci && npm test`. [RelayUITests](RelayUITests/RelayUITests.swift) walks through the app with XCUITest.

## Prototypes

[prototype/](prototype/) holds the original browser prototypes: [Mac](prototype/dist/Relay-Prototype.html), the [240 × 240 Muse Charm](prototype/dist/Relay-ESP32.html) and [phone](prototype/dist/RelayPhone.html). [Art/stick-figures](Art/stick-figures/) holds the illustrations.
