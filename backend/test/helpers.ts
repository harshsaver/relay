import { generateKeyPairSync, sign, type KeyObject } from 'node:crypto'
import { mkdtemp, readFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { ScriptedAgent, type Script } from '../src/agents/scripted.ts'
import { createApp, type App, type Config } from '../src/app.ts'
import { inProcessCrew, type Crew } from '../src/board.ts'
import { offerText, type Snapshot } from '../src/handoffs.ts'
import { LocalRunner } from '../src/runners/local.ts'
import { randomId, sha256, silentLog } from '../src/util.ts'

export const FIXTURE_BYTES = await readFile(fileURLToPath(new URL('../../examples/t17.json', import.meta.url)))

export type Harness = Awaited<ReturnType<typeof setup>>

/**
 * Relay with everything in this process: a board kept in memory and reached over its HTTP protocol,
 * temporary workspaces, a scripted fixer and a clock the test moves. People sign in with real
 * session tokens, and the sender signs offers with a real Ed25519 key.
 */
export async function setup(options: { script?: Script; crew?: Crew & { close(): void }; dataFile?: string } = {}) {
  const dir = await mkdtemp(join(tmpdir(), 'relay-test-'))
  const crew = options.crew ?? (await inProcessCrew('relay'))
  const runner = new LocalRunner(join(dir, 'work'))
  const agent = new ScriptedAgent(options.script ?? 'correct')
  const clock = { now: Date.now() }
  const config: Config = {
    dataFile: options.dataFile ?? join(dir, 'relay.db'),
    board: 'memory',
    channel: 'relay',
    runner: 'local',
    agent: `scripted:${options.script ?? 'correct'}`,
    workers: [],
    people: [{ handle: 'harsh', name: 'Harsh' }, { handle: 'rich', name: 'Rich' }, { handle: 'eve', name: 'Eve' }],
    agents: { nova: 'rich' },
    leaseSeconds: 60,
  }
  const events: { event: string; fields?: Record<string, unknown> }[] = []
  const app: App = await createApp(config, {
    crew,
    runner,
    agent,
    now: () => new Date(clock.now),
    log: (event, fields) => { events.push({ event, fields }); silentLog(event, fields) },
    pollMs: 25,
  })
  const tokens = { harsh: `t_harsh_${randomId('x')}`, rich: `t_rich_${randomId('x')}`, eve: `t_eve_${randomId('x')}` }
  for (const [handle, token] of Object.entries(tokens)) app.store.addToken(handle, token)

  async function call(who: keyof typeof tokens | null, method: string, path: string, body?: unknown) {
    const response = await app.handle(new Request(`http://relay.test${path}`, {
      method,
      headers: { ...(who ? { authorization: `Bearer ${tokens[who]}` } : {}), 'content-type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
    }))
    return { status: response.status, body: (await response.json()) as Snapshot & { error?: { code: string } } & Record<string, any> }
  }

  const keys = generateKeyPairSync('ed25519')
  const publicKey = (key: KeyObject) => Buffer.from((key.export({ format: 'jwk' }) as { x: string }).x, 'base64url').toString('base64')
  await call('harsh', 'PUT', '/v1/keys', { publicKey: publicKey(keys.publicKey) })

  /** A signed T-17 offer from Harsh to Nova. */
  function offer(overrides: Record<string, string> = {}, signWith = keys.privateKey) {
    const fixture = JSON.parse(FIXTURE_BYTES.toString('utf8')) as { ticket: string; source: string }
    const base = {
      id: randomId('offer'),
      recipient: 'rich',
      agent: 'nova',
      ticket: fixture.ticket,
      sourceRevision: sha256(fixture.source),
      artifact: FIXTURE_BYTES.toString('base64'),
      artifactDigest: sha256(FIXTURE_BYTES),
      expiresAt: new Date(clock.now + 10 * 60_000).toISOString(),
      ...overrides,
    }
    return { ...base, signature: sign(null, Buffer.from(offerText({ ...base, sender: 'harsh' })), signWith).toString('base64'), ...(overrides.signature ? { signature: overrides.signature } : {}) }
  }

  /** Sweeps and runs each worker role until nothing changes. */
  async function drive(rounds = 12) {
    for (let i = 0; i < rounds; i += 1) {
      const before = JSON.stringify(app.store.inStates(['offered', 'accepted', 'fixing', 'reviewing', 'awaiting_approval', 'approving', 'stopping']).map((h) => [h.id, h.version]))
      await app.service.sweep()
      await app.workers.tick('fix')
      await app.workers.tick('review')
      await app.workers.tick('approve')
      const after = JSON.stringify(app.store.inStates(['offered', 'accepted', 'fixing', 'reviewing', 'awaiting_approval', 'approving', 'stopping']).map((h) => [h.id, h.version]))
      if (before === after) return
    }
  }

  const task = async (id: string) => (await crew.team.thread(id, { limit: 1 })).message.task!
  const thread = async (id: string) => {
    const read = await crew.team.thread(id)
    return [read.message, ...read.replies].map((m) => ({ by: m.by.actor, text: m.text }))
  }

  return { app, crew, runner, agent, clock, call, offer, drive, task, thread, tokens, keys, events, dir, config }
}

/** Offers T-17 and has Rich accept it: answers the accepted snapshot. */
export async function accepted(h: Harness, overrides: Record<string, string> = {}) {
  const body = h.offer(overrides)
  const created = await h.call('harsh', 'POST', '/v1/handoffs', body)
  if (created.status !== 201) throw new Error(`offer: ${created.status} ${JSON.stringify(created.body)}`)
  const decided = await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'accept' })
  if (decided.status !== 200) throw new Error(`accept: ${decided.status} ${JSON.stringify(decided.body)}`)
  return { id: body.id, body, snapshot: decided.body }
}
