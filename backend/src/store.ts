import { chmodSync, mkdirSync } from 'node:fs'
import { dirname } from 'node:path'
import { DatabaseSync } from 'node:sqlite'
import type { TaskInBatch } from '@vercel/board'
import type { CheckResult } from './checks.ts'
import type { Scope } from './fixture.ts'
import { HttpError, sameJSON, sha256 } from './util.ts'

export type State =
  | 'offered'
  | 'declined'
  | 'expired'
  | 'accepted'
  | 'fixing'
  | 'reviewing'
  | 'awaiting_approval'
  | 'approving'
  | 'approved'
  | 'rejected'
  | 'failed'
  | 'stopping'
  | 'revoked'

/** States in which work may run or wait on Board. */
export const RUNNING: State[] = ['accepted', 'fixing', 'reviewing']
export const FINISHED: State[] = ['declined', 'expired', 'approved', 'rejected', 'failed', 'revoked']

export type StepKey = 'fix' | 'review' | 'approve'
export type TaskIds = Record<StepKey, string>

export type Candidate = {
  digest: string
  handoffId: string
  sourceRevision: string
  path: string
  source: string
  diff: string
  checks: { before: CheckResult; after: CheckResult }
  agent: string
  workspace: string
  createdAt: string
}

export type ReviewCheck = { name: string; ok: boolean; detail: string }

export type Review = {
  verdict: 'pass' | 'reject'
  reason: string | null
  candidateDigest: string
  reviewedDigest: string | null
  checks: ReviewCheck[]
  workspace: string
  at: string
}

export type Activity = { at: string; by: string; action: string; detail: string }

export type Handoff = {
  id: string
  version: number
  state: State
  sender: string
  recipient: string
  agent: string
  ticket: string
  /** The digest of the signed offer text: what makes two offers with one ID the same offer. */
  offerDigest: string
  signature: string
  /** The artifact's bytes, base64. It stays in this store: Board gets references and digests only. */
  artifact: string
  artifactDigest: string
  sourceRevision: string
  scope: Scope
  expiresAt: string
  decidedAt: string | null
  /** When the grant ends: acceptance plus `scope.maxSeconds`. Enforced here, whatever the client shows. */
  runDeadline: string | null
  /** Saved before the plan is sent, so a retry sends the same plan under the same key. */
  plan: { key: string; channel: string; tasks: TaskInBatch[] } | null
  tasks: TaskIds | null
  /** The epoch of the claim each step's worker holds. A result from any other claim is discarded. */
  claims: Partial<Record<StepKey, number>>
  candidate: string | null
  review: Review | null
  approvalHeld: boolean
  approval: { digest: string; by: string; at: string } | null
  workspaces: { id: string; role: 'fix' | 'review'; stopped: boolean }[]
  stopReason: 'revoked' | 'expired' | null
  failure: string | null
  activity: Activity[]
  createdAt: string
  updatedAt: string
}

export type Person = { handle: string; name: string }

export class Store {
  readonly db: DatabaseSync
  readonly now: () => Date

  constructor(path: string, now: () => Date = () => new Date()) {
    if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true, mode: 0o700 })
    this.db = new DatabaseSync(path)
    if (path !== ':memory:') chmodSync(path, 0o600)
    this.now = now
    this.db.exec(`
      PRAGMA journal_mode = WAL;
      PRAGMA busy_timeout = 5000;
      CREATE TABLE IF NOT EXISTS people (handle TEXT PRIMARY KEY, name TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS tokens (hash TEXT PRIMARY KEY, handle TEXT NOT NULL REFERENCES people(handle), created_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS keys (handle TEXT PRIMARY KEY REFERENCES people(handle), public_key TEXT NOT NULL, registered_at TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS handoffs (id TEXT PRIMARY KEY, state TEXT NOT NULL, version INTEGER NOT NULL, doc TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS handoffs_state ON handoffs(state);
      CREATE TABLE IF NOT EXISTS candidates (handoff_id TEXT NOT NULL, digest TEXT NOT NULL, doc TEXT NOT NULL, PRIMARY KEY (handoff_id, digest));
    `)
  }

  close() { this.db.close() }

  private tx<T>(fn: () => T): T {
    this.db.exec('BEGIN IMMEDIATE')
    try {
      const result = fn()
      this.db.exec('COMMIT')
      return result
    } catch (error) {
      this.db.exec('ROLLBACK')
      throw error
    }
  }

  // People, sessions and keys

  addPerson(person: Person) {
    this.db.prepare('INSERT INTO people (handle, name) VALUES (?, ?) ON CONFLICT(handle) DO UPDATE SET name = excluded.name').run(person.handle, person.name)
  }

  person(handle: string): Person | null {
    const row = this.db.prepare('SELECT handle, name FROM people WHERE handle = ?').get(handle) as Person | undefined
    return row ?? null
  }

  people(): Person[] {
    return this.db.prepare('SELECT handle, name FROM people ORDER BY handle').all() as Person[]
  }

  /** Saves a session token by its digest only. */
  addToken(handle: string, token: string) {
    if (!this.person(handle)) throw new Error(`no person ${handle}`)
    this.db.prepare('INSERT INTO tokens (hash, handle, created_at) VALUES (?, ?, ?)').run(sha256(token), handle, this.now().toISOString())
  }

  personForToken(token: string): Person | null {
    const row = this.db.prepare('SELECT p.handle, p.name FROM tokens t JOIN people p ON p.handle = t.handle WHERE t.hash = ?').get(sha256(token)) as Person | undefined
    return row ?? null
  }

  setKey(handle: string, publicKey: string) {
    this.db.prepare('INSERT INTO keys (handle, public_key, registered_at) VALUES (?, ?, ?) ON CONFLICT(handle) DO UPDATE SET public_key = excluded.public_key, registered_at = excluded.registered_at')
      .run(handle, publicKey, this.now().toISOString())
  }

  key(handle: string): string | null {
    const row = this.db.prepare('SELECT public_key FROM keys WHERE handle = ?').get(handle) as { public_key: string } | undefined
    return row?.public_key ?? null
  }

  // Handoffs

  insert(handoff: Handoff) {
    this.db.prepare('INSERT INTO handoffs (id, state, version, doc) VALUES (?, ?, ?, ?)').run(handoff.id, handoff.state, handoff.version, JSON.stringify(handoff))
  }

  get(id: string): Handoff | null {
    const row = this.db.prepare('SELECT doc FROM handoffs WHERE id = ?').get(id) as { doc: string } | undefined
    return row ? (JSON.parse(row.doc) as Handoff) : null
  }

  inStates(states: State[]): Handoff[] {
    const marks = states.map(() => '?').join(', ')
    const rows = this.db.prepare(`SELECT doc FROM handoffs WHERE state IN (${marks}) ORDER BY rowid`).all(...states) as { doc: string }[]
    return rows.map((r) => JSON.parse(r.doc) as Handoff)
  }

  forPerson(handle: string): Handoff[] {
    return (this.db.prepare('SELECT doc FROM handoffs ORDER BY rowid DESC LIMIT 200').all() as { doc: string }[])
      .map((r) => JSON.parse(r.doc) as Handoff)
      .filter((h) => h.sender === handle || h.recipient === handle)
  }

  /**
   * Changes a handoff in one transaction. `change` gets a copy and answers the new one, or null to
   * change nothing. Every change raises the version by one.
   */
  update(id: string, change: (handoff: Handoff) => Handoff | null): { handoff: Handoff; changed: boolean } {
    return this.tx(() => {
      const current = this.get(id)
      if (!current) throw new HttpError(404, 'not_found', 'No such handoff.')
      const next = change(structuredClone(current))
      if (!next) return { handoff: current, changed: false }
      next.version = current.version + 1
      next.updatedAt = this.now().toISOString()
      this.db.prepare('UPDATE handoffs SET state = ?, version = ?, doc = ? WHERE id = ?').run(next.state, next.version, JSON.stringify(next), id)
      return { handoff: next, changed: true }
    })
  }

  // Candidates: written once, never changed

  putCandidate(candidate: Candidate) {
    const existing = this.candidate(candidate.handoffId, candidate.digest)
    if (existing) {
      const same = (c: Candidate) => ({ ...c, createdAt: '', workspace: '', agent: '', checks: null })
      if (!sameJSON(same(existing), same(candidate))) {
        throw new Error(`candidate ${candidate.digest} already exists with other content`)
      }
      return
    }
    this.db.prepare('INSERT INTO candidates (handoff_id, digest, doc) VALUES (?, ?, ?)').run(candidate.handoffId, candidate.digest, JSON.stringify(candidate))
  }

  candidate(handoffId: string, digest: string): Candidate | null {
    const row = this.db.prepare('SELECT doc FROM candidates WHERE handoff_id = ? AND digest = ?').get(handoffId, digest) as { doc: string } | undefined
    return row ? (JSON.parse(row.doc) as Candidate) : null
  }
}
