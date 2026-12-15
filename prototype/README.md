# Original Relay prototypes

Download and open any of the standalone HTML files in a browser. They run offline. The original designs use the Nova demo identity. The [native iPhone app](../README.md) now uses owner names and supports nearby taps. The [Muse Charm simulator](#muse-charm-simulator) follows the current app.

| Preview | Start here |
| --- | --- |
| Mac | [Relay-Prototype.html](dist/Relay-Prototype.html) |
| Square Muse Charm concept · 240 × 240 logical pixels | [Relay-ESP32.html](dist/Relay-ESP32.html) |
| Phone browser | [RelayPhone.html](dist/RelayPhone.html) |
| Muse Charm simulator · current app UI | [Relay-MuseCharm.html](dist/Relay-MuseCharm.html) |

Mac and ESP32 share one interface. The device switch preserves the current step. The screen picker and arrow keys start a new scenario with fresh keys. In the phone version, tap **Docs → Run → Hand Off** to try the failing example.

## Quick walkthrough

1. From the empty Find My map, tap Find Nearby. Three pins appear for Harsh’s Muse, Rich’s Mac and X’s Mac. Tap a pin to open Discover. The device name in the upper right takes you back to the map.
2. Meet Nova and add her as a contact. Drag the task onto the orb or tap it.
3. Review the files, send T-17 and accept as Rich. Switch to ESP32 to follow the run.
4. Take the call, answer and choose the banner. Send the choice and try the preview.
5. Remove one member, then add two. Look for the warning on the second tap.
6. Approve the preview. Open Activity, alter a copy and verify the original. Export the original before restarting.

## Scope

The prototype plays both people and the agent in one browser. Discovery, access controls, Board, sandbox runs, calls, release steps and the physical device are simulated. The illustrated map uses no live location or device data. All three pins lead to the same Nova demo. The compact design uses 240 × 240 logical pixels. The square preview is a browser simulation. This directory contains no firmware.

The browser signs recorded workflow events with ML-DSA-65. This includes synthetic source files, choices, preview details and approval. Navigation and appearance changes are outside the log. The four signing keys are temporary and stay in one browser context. Export contains the public keys. Verify against an independent identity source and separately stored final hash before relying on such a log in production. Signing does not encrypt the export.

## Muse Charm simulator

[Relay-MuseCharm.html](dist/Relay-MuseCharm.html) shows a task landing on Rich’s Muse after Harsh’s tap, with the app’s copy, iOS system colors, Harsh’s stick figure and Rich’s agent logo. Download it and open it in a browser. It is one file and makes no network requests.

![Relay on Rich’s Muse: tap, incoming task, accept, working, fix ready](charm/media/relay-muse-charm.gif)

1. **Idle.** “Rich’s Muse” with Rich’s agent logo and “Ready”.
2. **Tap.** Click **Simulate tap** (or press <kbd>T</kbd>). The receive side of the tap plays at charm size: top-edge flash, three shockwaves, sparks and the task card dropping in.
3. **Incoming.** “Harsh sent you a task”, the T-17 card (send.ts · 1 failing check), **Accept** and **Not now**.
4. **Working.** “Rich’s agent is checking line 3” with a progress ring and bar.
5. **Done.** “Fix ready”, `message` → `text` and 1 check passing.
6. **No access.** The muted agent logo after **Not now** (“Rich declined”) or **Stop run** during Working (“Harsh revoked access”).

With **Auto-play** on, the flow plays by itself and Incoming accepts after a few seconds. Turn it off to drive each step with the controls. The screen chips jump to any screen. The header switches between System, Light and Dark. Keys: <kbd>T</kbd> tap, <kbd>A</kbd> accept, <kbd>N</kbd> not now, <kbd>S</kbd> stop, <kbd>R</kbd> reset, <kbd>P</kbd> pause. With `prefers-reduced-motion`, the tap effect is skipped and Incoming appears at once. URL options: `?theme=light|dark`, `?size=480`, `?auto=0` and `?bare=1` (device only, for recordings).

The frame draws the screen at 240 × 240. A real Muse Charm opens web pages at 480 × 480 CSS px (466 × 466 physical, corners of radius 144, camera at the top center), so the screen is built at that size, with the 240 layout at 2×. Switch the frame to **480 × 480** to see it at full size. [Relay-MuseCharm-Screen.html](dist/Relay-MuseCharm-Screen.html) is that screen alone, dark by default. A real Charm can open it: on the device a tap on Idle simulates the handoff, the buttons work and a long press pauses.

The sources are `charm/space.html` (the screen) and `charm/simulator.html` (the frame and controls). `node charm/build.mjs` inlines the art from `Art/stick-figures` and writes both files in `dist/`. It needs no dependencies. `npm run build` runs it too. `npm test` drives the simulator in light, dark and reduced motion; `npm run test:charm` runs only that check.

## Build from source

Use Node.js 26 and npm in this directory. The build regenerates the HTML files in `dist/` from the shared sources and the [Muse Charm sources](#muse-charm-simulator). The phone layout uses `mobile/phone.js` and `mobile/phone.css`.

```sh
npm ci
npm run build
```

For tests and PDF rendering, set `RELAY_CHROME` to the path of a local Chromium executable. Run `npm test` to exercise the Mac and square layouts, verify the exported signatures and drive the Muse Charm simulator. Run `npm run pdf` to render the screen guide in `dist/`.

After installing dependencies, run `node verify-log.mjs /path/to/relay-events.json` to verify an exported demo log. Verification uses the included public keys and checks event order, previous hashes and the final hash. It cannot identify a completely replaced log or establish who controls the signing keys.
