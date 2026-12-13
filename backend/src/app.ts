import { homedir } from 'node:os'
import { join } from 'node:path'
import { DroidAgent } from './agents/droid.ts'
import { ScriptedAgent, type Script } from './agents/scripted.ts'
import type { FixAgent } from './agents/types.ts'
import { inProcessCrew, liveCrew, type Crew } from './board.ts'
import { Handoffs, Stops } from './handoffs.ts'
import { api } from './http.ts'
import { LocalRunner } from './runners/local.ts'
import { SandboxRunner, factoryPolicy } from './runners/sandbox.ts'
import type { Runner } from './runners/types.ts'
import { Store, type StepKey } from './store.ts'
import { consoleLog, type Log } from './util.ts'
import { Workers } from './workers.ts'

export type Config = {
  dataFile: string
  board: 'vercel' | 'local' | 'memory'
  channel: string
  runner: 'local' | 'sandbox'
  agent: 'droid' | `scripted:${Script}`
  workers: StepKey[]
  people: { handle: string; name: string }[]
  agents: Record<string, string>
  leaseSeconds: number
}

const list = (value: string | undefined, fallback: string) => (value ?? fallback).split(',').map((s) => s.trim()).filter(Boolean)

export function configFromEnv(env = process.env): Config {
  const board = env.RELAY_BOARD ?? 'vercel'
  if (!['vercel', 'local', 'memory'].includes(board)) throw new Error('RELAY_BOARD is vercel, local or memory')
  const runner = env.RELAY_RUNNER ?? 'local'
  if (!['local', 'sandbox'].includes(runner)) throw new Error('RELAY_RUNNER is local or sandbox')
  const agent = env.RELAY_AGENT ?? 'scripted:correct'
  if (agent !== 'droid' && !/^scripted:(correct|later|scope|noop|stall)$/.test(agent)) throw new Error('RELAY_AGENT is droid or scripted:<correct|later|scope|noop|stall>')
  return {
    dataFile: env.RELAY_DATA ?? join(process.cwd(), '.relay', 'relay.db'),
    board: board as Config['board'],
    channel: env.RELAY_BOARD_CHANNEL ?? 'relay',
    runner: runner as Config['runner'],
    agent: agent as Config['agent'],
    workers: list(env.RELAY_WORKERS, 'fix,review,approve') as StepKey[],
    people: list(env.RELAY_PEOPLE, 'harsh:Harsh,rich:Rich').map((p) => {
      const [handle = '', name = handle] = p.split(':')
      return { handle, name }
    }),
    agents: Object.fromEntries(list(env.RELAY_AGENTS, 'nova:rich').map((a) => a.split(':') as [string, string])),
    leaseSeconds: Number(env.RELAY_LEASE_SECONDS ?? 120),
  }
}

function runnerFor(config: Config): Runner {
  if (config.runner === 'local') return new LocalRunner(process.env.RELAY_WORK_DIR)
  const key = process.env.FACTORY_API_KEY
  return new SandboxRunner(
    config.agent === 'droid' && key
      ? { agentPolicy: () => factoryPolicy(key), agentEnv: { FACTORY_API_KEY: 'set-by-the-sandbox-proxy' } }
      : {},
  )
}

/**
 * What `droid` on this machine needs to find its login: a FACTORY_API_KEY, or the `droid` login in
 * the user's keyring, which it reaches through the session bus. Only `droid` gets these; the
 * example under review runs with none of them.
 */
function droidLogin(): Record<string, string> {
  const env: Record<string, string> = { HOME: process.env.HOME ?? homedir() }
  for (const name of ['FACTORY_API_KEY', 'XDG_RUNTIME_DIR', 'DBUS_SESSION_BUS_ADDRESS']) {
    const value = process.env[name]
    if (value) env[name] = value
  }
  return env
}

function agentFor(config: Config): FixAgent {
  if (config.agent !== 'droid') return new ScriptedAgent(config.agent.slice('scripted:'.length) as Script)
  return config.runner === 'sandbox'
    ? new DroidAgent({ install: true })
    : new DroidAgent({ env: droidLogin() })
}

export type App = {
  store: Store
  crew: Crew
  service: Handoffs
  workers: Workers
  handle: (request: Request) => Promise<Response>
  close(): void
}

/** Puts Relay together: the store, the board and its worker profiles, the runner, the agent and the API. */
export async function createApp(config: Config, options: { log?: Log; now?: () => Date; crew?: Crew; runner?: Runner; agent?: FixAgent; pollMs?: number } = {}): Promise<App> {
  const log = options.log ?? consoleLog
  const now = options.now ?? (() => new Date())
  const store = new Store(config.dataFile, now)
  for (const person of config.people) store.addPerson(person)
  const crew = options.crew ?? (config.board === 'vercel' ? await liveCrew(config.channel) : await inProcessCrew(config.channel, config.board === 'local' ? { dir: join(process.cwd(), '.board') } : {}))
  const stops = new Stops()
  const workers = new Workers({
    store,
    crew,
    runner: options.runner ?? runnerFor(config),
    agent: options.agent ?? agentFor(config),
    stops,
    log,
    now,
    leaseSeconds: config.leaseSeconds,
    pollMs: options.pollMs ?? 1_000,
  })
  const service = new Handoffs({ store, crew, stops, log, now, agents: config.agents, completeApproval: (id) => workers.completeApproval(id) })
  return {
    store,
    crew,
    service,
    workers,
    handle: api(service, store, crew, log),
    close() {
      workers.stop()
      store.close()
      if ('close' in crew && typeof crew.close === 'function') crew.close()
    },
  }
}
