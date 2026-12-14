import { createHash, randomBytes } from 'node:crypto'

export const sha256 = (data: string | Uint8Array): string =>
  'sha256:' + createHash('sha256').update(data).digest('hex')

/** The first 12 hex characters of a digest: enough to tell candidates apart in a Board reply. */
export const short = (digest: string): string => digest.replace(/^sha256:/, '').slice(0, 12)

export const randomId = (prefix: string): string => `${prefix}_${randomBytes(12).toString('base64url')}`

export const sleep = (ms: number, signal?: AbortSignal): Promise<void> =>
  new Promise((resolve, reject) => {
    if (signal?.aborted) return reject(signal.reason)
    const timer = setTimeout(resolve, ms)
    signal?.addEventListener('abort', () => { clearTimeout(timer); reject(signal.reason) }, { once: true })
  })

export class HttpError extends Error {
  status: number
  code: string
  constructor(status: number, code: string, message: string) {
    super(message)
    this.status = status
    this.code = code
  }
}

/** Deep equality for JSON values. Key order doesn't matter, array order does. */
export function sameJSON(a: unknown, b: unknown): boolean {
  if (a === b) return true
  if (typeof a !== typeof b || a === null || b === null || typeof a !== 'object') return false
  if (Array.isArray(a) !== Array.isArray(b)) return false
  if (Array.isArray(a) && Array.isArray(b)) return a.length === b.length && a.every((v, i) => sameJSON(v, b[i]))
  const ka = Object.keys(a as object).sort()
  const kb = Object.keys(b as object).sort()
  return sameJSON(ka, kb) && ka.every((k) => sameJSON((a as Record<string, unknown>)[k], (b as Record<string, unknown>)[k]))
}

/** A Board error's code, or undefined for anything else. */
export const boardCode = (error: unknown): string | undefined =>
  typeof error === 'object' && error !== null && 'code' in error && typeof error.code === 'string' && 'status' in error
    ? error.code
    : undefined

export type Log = (event: string, fields?: Record<string, unknown>) => void

export const consoleLog: Log = (event, fields = {}) =>
  console.log(JSON.stringify({ at: new Date().toISOString(), event, ...fields }))

export const silentLog: Log = () => {}
