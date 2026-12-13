import { randomBytes } from 'node:crypto'
import { EXPECTED_TEXT, type Fixture, type Outcome, type Scope } from './fixture.ts'
import type { Workspace } from './runners/types.ts'

/**
 * The protected harness. It stands in for Messenger SDK v2.4.0, runs one example and reports what
 * `client.send` received. It lives in `.relay/`, outside the editable checkout, and the reviewer
 * writes its own copy into a fresh workspace, so a fixer can't change what the review runs.
 *
 * The example runs in the same process, so the harness keeps what it relies on before importing it,
 * and tags its one result line with a nonce the example can't read: Node's permission model limits
 * file reads to the workspace, and the nonce leaves the environment before the import.
 */
export const HARNESS = String.raw`import fs from 'node:fs'
import { pathToFileURL } from 'node:url'
const writeSync = fs.writeSync
const stringify = JSON.stringify
const ownKeys = Reflect.ownKeys
const nonce = process.env.RELAY_NONCE
delete process.env.RELAY_NONCE
const [file, expected] = process.argv.slice(2)
const fail = (code, message) => Object.assign(new Error(message), { code })
let sent
let calls = 0
globalThis.Messenger = class Messenger {
  async send(payload) {
    calls += 1
    if (calls > 1) throw fail('error', 'client.send was called more than once')
    sent = payload
    if (payload === null || typeof payload !== 'object') throw fail('error', 'client.send expects an object')
    for (const key of ownKeys(payload)) {
      if (key !== 'text') throw fail('unknown_field', 'Unknown field “' + String(key) + '”. SDK v2.4.0 requires “text”.')
    }
    if (typeof payload.text !== 'string') throw fail('missing_field', 'Missing field “text”.')
    return { id: 'msg_fixture', sent: false }
  }
}
let result
try {
  await import(pathToFileURL(file).href)
  if (calls === 0) result = { outcome: 'error', detail: 'client.send was not called' }
  else if (sent.text === expected) result = { outcome: 'pass', detail: 'client.send accepted { text } · SDK v2.4.0' }
  else result = { outcome: 'payload_mismatch', detail: 'text didn’t carry the expected message' }
} catch (error) {
  const code = error && typeof error.code === 'string' && ['unknown_field', 'missing_field'].includes(error.code) ? error.code : 'error'
  result = { outcome: code, detail: String(error && error.message ? error.message : error).slice(0, 200) }
}
writeSync(1, '\nRELAY ' + nonce + ' ' + stringify(result) + '\n')
`

export type CheckResult = { outcome: Outcome; detail: string }

/** Runs one example file (relative to the workspace root) under the protected harness. */
export async function runExample(ws: Workspace, file: string, signal?: AbortSignal): Promise<CheckResult> {
  const nonce = randomBytes(16).toString('hex')
  const run = await ws.exec(
    'node',
    [
      '--permission',
      `--allow-fs-read=${ws.root}`,
      '--experimental-strip-types',
      '--no-warnings',
      `${ws.root}/.relay/harness.mjs`,
      `${ws.root}/${file}`,
      EXPECTED_TEXT,
    ],
    { env: { RELAY_NONCE: nonce }, timeoutMs: 15_000, signal },
  )
  const line = run.stdout.split('\n').find((l) => l.startsWith(`RELAY ${nonce} `))
  if (!line) return { outcome: 'error', detail: `the example produced no result (exit ${run.exitCode})` }
  try {
    const parsed = JSON.parse(line.slice(`RELAY ${nonce} `.length)) as CheckResult
    return { outcome: parsed.outcome, detail: String(parsed.detail).slice(0, 200) }
  } catch {
    return { outcome: 'error', detail: 'the harness result was unreadable' }
  }
}

const git = (ws: Workspace, args: string[], signal?: AbortSignal) =>
  ws.exec('git', ['-c', 'user.name=relay', '-c', 'user.email=relay@localhost', '-c', 'core.hooksPath=/dev/null', ...args], {
    cwd: 'repo',
    env: { GIT_CONFIG_NOSYSTEM: '1' },
    timeoutMs: 30_000,
    signal,
  })

async function must(step: string, run: Promise<{ exitCode: number; stderr: string }>) {
  const { exitCode, stderr } = await run
  if (exitCode !== 0) throw new Error(`${step} failed (exit ${exitCode}): ${stderr.slice(0, 200)}`)
}

/** Writes the example into `repo/` as one commit, and the harness into `.relay/`. */
export async function prepare(ws: Workspace, path: string, source: string, signal?: AbortSignal) {
  await ws.write({ [`repo/${path}`]: source, '.relay/harness.mjs': HARNESS })
  await must('git init', git(ws, ['init', '-q'], signal))
  await must('git add', git(ws, ['add', '-A'], signal))
  await must('git commit', git(ws, ['commit', '-q', '-m', 'pinned source'], signal))
}

/** Everything that changed in `repo/` since `prepare`, new files included. */
export async function diffOf(ws: Workspace, signal?: AbortSignal): Promise<string> {
  await must('git add', git(ws, ['add', '-A'], signal))
  const run = await git(ws, ['diff', '--cached', '--no-color', '--no-ext-diff', '--no-renames', 'HEAD'], signal)
  if (run.exitCode !== 0) throw new Error(`git diff failed: ${run.stderr.slice(0, 200)}`)
  return run.stdout
}

export type Change = { path: string; status: string; oldMode: string; newMode: string }

/** What actually changed in `repo/`, read back from Git rather than from the diff's own headers. */
export async function changesOf(ws: Workspace, signal?: AbortSignal): Promise<Change[]> {
  await must('git add', git(ws, ['add', '-A'], signal))
  const run = await git(ws, ['diff', '--cached', '--raw', '--no-renames', '-z', 'HEAD'], signal)
  if (run.exitCode !== 0) throw new Error(`git diff failed: ${run.stderr.slice(0, 200)}`)
  const parts = run.stdout.split('\0').filter(Boolean)
  const changes: Change[] = []
  for (let i = 0; i + 1 < parts.length; i += 2) {
    const [oldMode = '', newMode = '', , , status = ''] = parts[i]!.replace(/^:/, '').split(' ')
    changes.push({ path: parts[i + 1]!, status, oldMode, newMode })
  }
  return changes
}

/** Applies a diff to `repo/`. Git refuses paths outside the checkout. */
export async function apply(ws: Workspace, diff: string, signal?: AbortSignal): Promise<{ ok: boolean; detail: string }> {
  await ws.write({ '.relay/candidate.diff': diff })
  for (const args of [['apply', '--check', '../.relay/candidate.diff'], ['apply', '../.relay/candidate.diff']]) {
    const run = await git(ws, args, signal)
    if (run.exitCode !== 0) return { ok: false, detail: run.stderr.trim().slice(0, 200) || `git ${args[0]} failed` }
  }
  return { ok: true, detail: 'applied' }
}

/** Changes the scope doesn't allow: anything but an in-place edit of a regular file it names. */
export function outOfScope(changes: Change[], scope: Scope): string[] {
  return changes
    .filter((c) => !(c.status === 'M' && c.oldMode === '100644' && c.newMode === '100644' && scope.write.includes(c.path)))
    .map((c) => `${c.status} ${c.path}`)
}

/** Lines that differ from the original outside the example's line. A repair of line 3 touches only line 3. */
export function linesOutside(original: string, candidate: string, line: number): number[] {
  const a = original.split('\n')
  const b = candidate.split('\n')
  const changed: number[] = []
  for (let i = 0; i < Math.max(a.length, b.length); i += 1) {
    if (i + 1 !== line && a[i] !== b[i]) changed.push(i + 1)
  }
  return changed
}

/** Each fixture case as its own example, to prove the harness tells the outcomes apart. */
export function caseFiles(fixture: Fixture): Record<string, string> {
  return Object.fromEntries(
    fixture.cases.map((c, i) => [`.relay/cases/case-${i + 1}.ts`, `const client = new Messenger()\n\nawait client.send(${JSON.stringify(c.input)})\n`]),
  )
}
