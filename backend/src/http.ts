import type { Crew } from './board.ts'
import { snapshot, type Handoffs } from './handoffs.ts'
import type { Person, Store } from './store.ts'
import { HttpError, type Log } from './util.ts'

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } })

const MAX_BODY = 128 * 1024

async function bodyOf(request: Request): Promise<Record<string, unknown>> {
  const text = await request.text()
  if (text.length > MAX_BODY) throw new HttpError(413, 'too_large', 'The request body is too large.')
  if (!text) return {}
  try {
    const value = JSON.parse(text)
    if (value && typeof value === 'object' && !Array.isArray(value)) return value as Record<string, unknown>
  } catch {}
  throw new HttpError(400, 'invalid_json', 'The body is a JSON object.')
}

/** The caller, from the session's bearer token. Identity never comes from the request body. */
function authenticate(request: Request, store: Store): Person {
  const header = request.headers.get('authorization') ?? ''
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : ''
  const person = token ? store.personForToken(token) : null
  if (!person) throw new HttpError(401, 'unauthenticated', 'Sign in with your Relay session token.')
  return person
}

/** Relay's HTTP API: `(Request) => Response`, so tests call it without a port. */
export function api(service: Handoffs, store: Store, crew: Crew, log: Log) {
  const view = (h: Parameters<typeof snapshot>[0]) => snapshot(h, store, crew)
  return async (request: Request): Promise<Response> => {
    const url = new URL(request.url)
    const route = `${request.method} ${url.pathname}`
    try {
      if (route === 'GET /health') return json(200, { ok: true })
      const caller = authenticate(request, store)
      if (route === 'GET /v1/me') return json(200, { handle: caller.handle, name: caller.name, keyRegistered: store.key(caller.handle) !== null, board: crew.where })
      if (route === 'PUT /v1/keys') return json(200, service.registerKey(caller, (await bodyOf(request)).publicKey))
      if (route === 'GET /v1/handoffs') return json(200, { handoffs: service.list(caller).map(view) })
      if (route === 'POST /v1/handoffs') {
        const { status, handoff } = service.offer(caller, (await bodyOf(request)) as never)
        return json(status, view(handoff))
      }
      const match = url.pathname.match(/^\/v1\/handoffs\/([A-Za-z0-9_-]{1,64})(?:\/(decision|revoke|approve))?$/)
      if (match) {
        const [, id = '', action] = match
        if (request.method === 'GET' && !action) return json(200, view(service.get(caller, id)))
        if (request.method === 'POST' && action === 'decision') return json(200, view(await service.decide(caller, id, (await bodyOf(request)).decision)))
        if (request.method === 'POST' && action === 'revoke') {
          const h = await service.revoke(caller, id)
          return json(h.state === 'stopping' ? 202 : 200, view(h))
        }
        if (request.method === 'POST' && action === 'approve') return json(200, view(await service.approve(caller, id, (await bodyOf(request)).reviewedDigest)))
      }
      throw new HttpError(404, 'no_route', `No route for ${route}.`)
    } catch (error) {
      if (error instanceof HttpError) return json(error.status, { error: { code: error.code, message: error.message } })
      log('http.error', { route, message: error instanceof Error ? error.message : String(error) })
      return json(500, { error: { code: 'internal', message: 'Relay hit an error. Try again.' } })
    }
  }
}
