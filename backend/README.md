# Relay API

The server behind Relay's live mode. Harsh's phone signs a handoff offer for T-17. Rich accepts it from his own session. Relay then plans three Board tasks and runs them with three distinct worker profiles:

```text
offer (signed) ──accept──▶ Board plan: fix ──▶ review ──▶ approve
                                       │         │          │
                              relay-fix  relay-review  relay-approval
                              Rich’s agent (Droid) fresh sandbox  waits for Harsh
                              returns diff  applies diff,  approves the exact
                              + digest      runs protected  reviewed digest
                                            checks
```

- **Fix** (`relay-fix`, Rich’s agent): a disposable workspace with the pinned T-17 source. A Factory Droid edits `send.ts`, and Relay returns the diff, the candidate digest and the before and after check output.
- **Review** (`relay-review`): a fresh workspace that never saw the fix. It applies the diff to the pinned source and runs the protected harness. It passes only if the diff touches line 3 of `send.ts` and nothing else, and if `client.send` captures `Hello` under `text`. `Later` fails, and so do edits out of scope.
- **Approve** (`relay-approval`): waits on Board as `awaiting_approval` until Harsh approves the digest the reviewer passed. Approval records a decision. Relay never pushes, merges or deploys the candidate.

Board threads carry only steps, outcome codes and 12-character digests. Source, diffs, tokens and keys stay in the server's store.

## Requirements

- Node 22.18 or later (for type stripping and `node:sqlite`)
- For a Vercel Board: the Vercel CLI and a login on the team that owns the board
- For the fix step: `droid` (Factory) with a login or `FACTORY_API_KEY`
- For Vercel Sandbox: credentials for a linked project

## Install and test

```sh
cd backend
npm ci
npm test          # 20 tests, about 5 seconds, against an in-process local board
npm run typecheck
```

The tests need no network and no credentials. They serve `@vercel/board`'s `local()` backend over HTTP inside the test process, the way `vb serve` does, so each worker profile is its own Board actor with its own claims.

## Run it locally

Without Vercel or Factory, with a local board and a scripted fixer:

```sh
cd backend
RELAY_BOARD=local RELAY_RUNNER=local RELAY_AGENT=scripted:correct npm start
# {"event":"relay.listening","url":"http://127.0.0.1:8787",...}
```

In another terminal, make a session token for each person. Tokens are stored hashed, so save them when they're printed:

```sh
npm run relay -- admin token harsh    # prints Harsh's token once
npm run relay -- admin token rich
```

Then play both people with the CLI:

```sh
export RELAY_URL=http://127.0.0.1:8787
RELAY_TOKEN=<harsh> npm run relay -- offer           # signs and sends T-17 to Rich’s agent
RELAY_TOKEN=<rich>  npm run relay -- inbox
RELAY_TOKEN=<rich>  npm run relay -- accept <id>
RELAY_TOKEN=<harsh> npm run relay -- watch <id>      # offered → fixing → reviewing → awaiting_approval
RELAY_TOKEN=<harsh> npm run relay -- approve <id>    # approves the reviewed digest
```

`offer` keeps Harsh's Ed25519 key in `~/.config/relay/harsh-ed25519.pem` (or `RELAY_KEY_FILE`). `revoke <id>`, `decline <id>` and `show <id>` do what they say.

To let a real Droid make the fix on this machine, log in to `droid` once (or set `FACTORY_API_KEY`) and start with `RELAY_AGENT=droid`. With `RELAY_RUNNER=local`, Droid runs as your user, with your home directory and its login, in a temporary copy of the example. That's for development only: the isolation comes from `RELAY_RUNNER=sandbox`. The example under review runs with an almost empty environment and Node's permission model in either runner.

## Run it against Vercel Board

1. Log in and link the backend to the Vercel project that owns the board:

   ```sh
   npm i -g vercel
   vercel login
   cd backend && vercel link
   ```

2. Start with `RELAY_BOARD=vercel` (the default). Relay posts in the `relay` channel (`RELAY_BOARD_CHANNEL`). Locally it acts as you, with your `vercel login`. Deployed on the board's own project, it acts as that project with its OIDC token.

3. **Worker profiles.** `relay-fix`, `relay-review` and `relay-approval` are profiles of Relay's own principal, so they need no setup: each task's `for` is the full actor, `<principal>+<profile>`, and a profile can claim only tasks addressed to it.

4. **The team's Board grant.** Run locally, Relay acts as you, and a person on the team needs no grant. Deployed, Relay acts as its project, and Vercel's board answers 404 `no_board` or 403 `board_not_granted` until someone on the team grants that project the board, in each environment it runs in. Relay needs `read`, `post` and `label` in its channel, never `manage`:

   ```sh
   npx vb grants create --project <relay-project> --environment production --can relay=read,post,label
   ```

   `read`, `post` and `label` create, claim and work tasks, and change the tasks Relay made. The refusal itself prints the exact command for the project and environment. This step follows the Board SDK's docs and hasn't been run against a hosted board yet.

5. To run each worker in its own process, start the API with `RELAY_WORKERS=` and run `npm run worker -- fix` (and `review`, `approve`) on the same machine, with the same `RELAY_DATA` and board.

To try the Board path without Vercel, `npx vb serve` starts a local board and prints its URL. Start Relay with `BOARD_URL=<that url>` and `RELAY_BOARD=vercel`.

## Run each step in Vercel Sandbox

`RELAY_RUNNER=sandbox` opens a fresh Vercel Sandbox for each step:

- The **review** sandbox has a `deny-all` network policy.
- The **fix** sandbox reaches only `registry.npmjs.org` (to install `droid`) and Factory's API. The sandbox's proxy adds the `FACTORY_API_KEY` header to Factory's requests, so the key never enters the sandbox.
- Credentials: `vercel env pull` gives `VERCEL_OIDC_TOKEN` in a linked project. For local runs, `VERCEL_TOKEN`, `VERCEL_TEAM_ID` and `VERCEL_PROJECT_ID` work too.
- Revoke, expiry and a lost claim stop the sandbox. Late output from a stopped sandbox is discarded.

## Live mode on the iPhone

1. Start the API. The Simulator can use `http://localhost:8787`. A phone needs HTTPS: put a tunnel or a proxy in front.
2. In the app, open the ellipsis menu, turn on **Live handoff**, and enter the server, Harsh's token and the recipient (`rich`). The token and the signing key stay in the Keychain.
3. Tap **Docs → Run → Hand Off** and send T-17. The phone registers its key and signs the offer.
4. Rich accepts from his own session: `RELAY_TOKEN=<rich> npm run relay -- accept <id>`.
5. The phone polls the snapshot every 2 seconds. **View result** opens once the reviewer passes. **Try the fix** shows the returned line 3 and the returned diff, and **Approve** sends the reviewed digest.
6. A relaunch resumes the same handoff by its ID. The scene picker still runs the offline demo.

`Checks/LiveChecks.swift` drives this flow through `LiveClient` and `RelaySession`, without the UI:

```sh
work="$(mktemp -d)"
xcrun swiftc -parse-as-library Relay/Receipts.swift Relay/RelaySession.swift Relay/LiveClient.swift Checks/LiveChecks.swift -o "$work/live-checks"
RELAY_URL=http://127.0.0.1:8787 HARSH_TOKEN=<harsh> RICH_TOKEN=<rich> "$work/live-checks"
```

Run it from the repository root. It stores a token and a signing key under the `relay.live` Keychain service. On Linux, `Checks/linux/run.sh` runs the same checks in the `swift:6.2-noble` image with stand-ins for CryptoKit and the Keychain.

## API

All routes but `/health` take `Authorization: Bearer <session token>`. Errors are `{"error":{"code","message"}}`.

| Route | Who | What |
| --- | --- | --- |
| `GET /v1/me` | anyone signed in | your handle and name |
| `PUT /v1/keys` | anyone | registers your Ed25519 public key (raw, base64) |
| `POST /v1/handoffs` | sender | a signed offer. Same ID and content: the same handoff. Same ID, other content: `409 offer_conflict` |
| `GET /v1/handoffs` | sender or recipient | your handoffs |
| `GET /v1/handoffs/:id` | sender or recipient | the snapshot: state, Board task IDs, result, activity |
| `POST /v1/handoffs/:id/decision` | recipient | `{"decision":"accept"}` or `"decline"`. Nothing runs before accept |
| `POST /v1/handoffs/:id/revoke` | sender | cancels the Board tasks and stops the work. `202` while it stops |
| `POST /v1/handoffs/:id/approve` | sender | `{"reviewedDigest":"sha256:…"}`, the digest the reviewer passed. Any other: `409 stale_approval` |

An offer names its ID, recipient, agent, ticket, source revision, artifact digest and expiry (15 minutes at most). Its signature covers all of them. Today the API accepts only the public T-17 fixture as the artifact.

## Configuration

`.env.example` lists every variable. Copy it to `.env.local` (ignored by git) and start with `node --env-file=.env.local --no-warnings src/server.ts`.

| Variable | Default | |
| --- | --- | --- |
| `RELAY_BOARD` | `vercel` | `vercel`, `local` (under `.board/`) or `memory` |
| `RELAY_RUNNER` | `local` | `local` or `sandbox` |
| `RELAY_AGENT` | `scripted:correct` | `droid`, or `scripted:correct\|later\|scope\|noop\|stall` |
| `RELAY_DATA` | `.relay/relay.db` | the SQLite store, created with mode 0600 |
| `RELAY_PEOPLE` | `harsh:Harsh,rich:Rich` | who can sign in |
| `RELAY_AGENTS` | `nova:rich` | each agent and its owner |
| `RELAY_LEASE_SECONDS` | `120` | Board claim lease, renewed at a third. At most 300 on Vercel's board |

## Guarantees and their tests

| Requirement | Test in `test/handoff.test.ts` |
| --- | --- |
| A retry gives the same offer, the same plan and the same three task IDs | idempotent offer and accept |
| An offer ID reused with other content is refused | `409 offer_conflict` |
| Decline and expiry start no worker and create no task | decline, expiry |
| Revoke stops the workspace, cancels the tasks, and ignores late output | revoke |
| Fix, review and approval are three different Board actors | happy path |
| `Later`, an out-of-scope edit or an empty fix can't reach approval | `Later` rejected, out of scope, noop |
| A lost review claim can't unlock approval | lost claim |
| Board threads hold no source, diff, token or key | redaction |
| A crash after the plan, or a restart, resumes by handoff ID | crash after createMany, resume |
| Only the recipient decides, only the sender revokes and approves | auth roles |
| A forged result line, patched globals or reads outside the workspace fail the harness | `test/checks.test.ts` |
