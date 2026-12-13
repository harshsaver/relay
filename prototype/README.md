# Original Relay prototypes

Download and open any of the standalone HTML files in a browser. They run offline. The original designs use the Nova demo identity. The [native iPhone app](../README.md) now uses owner names and supports nearby taps.

| Preview | Start here |
| --- | --- |
| Mac | [Relay-Prototype.html](dist/Relay-Prototype.html) |
| Square Muse Charm concept · 240 × 240 logical pixels | [Relay-ESP32.html](dist/Relay-ESP32.html) |
| Phone browser | [RelayPhone.html](dist/RelayPhone.html) |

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

## Build from source

Use Node.js 26 and npm in this directory. The build regenerates all three files in `dist/` from the shared sources. The phone layout uses `mobile/phone.js` and `mobile/phone.css`.

```sh
npm ci
npm run build
```

For tests and PDF rendering, set `RELAY_CHROME` to the path of a local Chromium executable. Run `npm test` to exercise the Mac and square layouts and verify the exported signatures. Run `npm run pdf` to render the screen guide in `dist/`.

After installing dependencies, run `node verify-log.mjs /path/to/relay-events.json` to verify an exported demo log. Verification uses the included public keys and checks event order, previous hashes and the final hash. It cannot identify a completely replaced log or establish who controls the signing keys.
