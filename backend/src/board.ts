import { board, type Board } from '@vercel/board'
import { local } from '@vercel/board/backend-local'
import { randomBytes } from 'node:crypto'
import type { StepKey } from './store.ts'

/** The worker profiles, one per step. Each claims only the task assigned to it. */
export const PROFILES: Record<StepKey, string> = { fix: 'relay-fix', review: 'relay-review', approve: 'relay-approval' }

/**
 * The handles Relay works through: the team's, which makes and owns each plan and cancels it on
 * revoke, and one per worker profile.
 */
export type Crew = {
  team: Board
  workers: Record<StepKey, Board>
  /** Each profile's actor, which a plan assigns its task to. */
  actors: Record<StepKey, string>
  channel: string
  /** Where the board is, for the README and logs. */
  where: string
}

export async function crewOf(team: Board, channel: string, where: string): Promise<Crew> {
  const workers = {
    fix: team.as(PROFILES.fix),
    review: team.as(PROFILES.review),
    approve: team.as(PROFILES.approve),
  }
  const actors = {
    fix: (await workers.fix.me()).actor,
    review: (await workers.review.me()).actor,
    approve: (await workers.approve.me()).actor,
  }
  return { team, workers, actors, channel, where }
}

/**
 * The team's board in Vercel's API, or the board at `BOARD_URL` (`vb serve`). In a linked project
 * on a deployment it acts as the project, with its OIDC token; on a machine, as whoever `vercel
 * login` is.
 */
export async function liveCrew(channel: string): Promise<Crew> {
  const where = process.env.BOARD_URL ? `board at ${process.env.BOARD_URL}` : 'team board in Vercel’s API'
  return crewOf(board(), channel, where)
}

const served = new Map<string, Board>()
let intercepting = false

/**
 * A board kept in this process, in memory or under `.board/`, reached over the board's own HTTP
 * protocol without a port: requests for its URL go straight to its handler. Calls go through
 * `board()` with a principal and profiles exactly as on Vercel's board, so `for`, claims and
 * ownership behave the same. For tests and offline development.
 */
export async function inProcessCrew(channel: string, options: { dir?: string } = {}): Promise<Crew & { close(): void }> {
  const url = `http://127.0.0.1:9/relay-${randomBytes(6).toString('hex')}/api/board`
  const secret = randomBytes(24).toString('base64url')
  const server = board({
    backend: local(options.dir ? { dir: options.dir } : { memory: true }),
    url,
    authenticate: async (request) => (request.credential === secret ? { id: 'local:user:relay', kind: 'person', handle: 'relay' } : null),
  })
  served.set(url, server)
  if (!intercepting) {
    intercepting = true
    const real = globalThis.fetch
    globalThis.fetch = (input, init) => {
      const request = new Request(input, init)
      for (const [prefix, handler] of served) if (request.url.startsWith(prefix)) return handler.fetch(request)
      return real(request)
    }
  }
  // board() finds a board at a URL through the environment, the way `vb` does.
  process.env.BOARD_URL = url
  process.env.BOARD_TOKEN = secret
  const team = board()
  const crew = await crewOf(team, channel, options.dir ? `local board in ${options.dir}` : 'in-memory board')
  return { ...crew, close: () => { served.delete(url) } }
}
