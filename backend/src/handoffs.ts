import { createPublicKey, verify } from 'node:crypto'
import type { TaskInBatch } from '@vercel/board'
import { PROFILES, type Crew } from './board.ts'
import { PLAN, T17, revisionOf, type Fixture } from './fixture.ts'
import { FINISHED, RUNNING, type Handoff, type Person, type State, type Store } from './store.ts'
import { HttpError, boardCode, sameJSON, sha256, type Log } from './util.ts'

/** An offer may wait this long for its recipient. */
export const MAX_OFFER_SECONDS = 15 * 60

/** What the live transport is, said plainly in every snapshot. */
export const TRANSPORT =
  'Relay API over HTTPS with bearer sessions. The synthetic T-17 fixture reaches the API in the clear: end-to-end encryption waits for recipient-key enrollment and portable envelopes. Board gets references, digests and status only.'

export type OfferInput = {
  id: string
  recipient: string
  agent: string
  ticket: string
  sourceRevision: string
  /** The fixture's bytes, base64. */
  artifact: string
  artifactDigest: string
  expiresAt: string
  /** Ed25519 over `offerText`, base64. */
  signature: string
}

/** The text a sender signs. Plain lines, so a phone and a server build the same bytes. */
export const offerText = (o: Omit<OfferInput, 'artifact' | 'signature'> & { sender: string }) =>
  [
    'relay-offer-v1',
    `id=${o.id}`,
    `sender=${o.sender}`,
    `recipient=${o.recipient}`,
    `agent=${o.agent}`,
    `ticket=${o.ticket}`,
    `sourceRevision=${o.sourceRevision}`,
    `artifactDigest=${o.artifactDigest}`,
    `expiresAt=${o.expiresAt}`,
  ].join('\n')

/** Ends work running in this process for a handoff, the moment it's revoked or expires. */
export class Stops {
  private readonly running = new Map<string, Set<AbortController>>()

  register(id: string, controller: AbortController) {
    const set = this.running.get(id) ?? new Set()
    set.add(controller)
    this.running.set(id, set)
  }

  unregister(id: string, controller: AbortController) {
    this.running.get(id)?.delete(controller)
  }

  abort(id: string, reason: string) {
    for (const controller of this.running.get(id) ?? []) controller.abort(new Error(reason))
  }
}

export type ServiceDeps = {
  store: Store
  crew: Crew
  stops: Stops
  log: Log
  now: () => Date
  /** Agents and the person each answers to. */
  agents: Record<string, string>
  /** Finishes an owner's approval on Board: the approval handler's. */
  completeApproval: (id: string) => Promise<void>
  /** For tests: runs after Board answers a plan and before its IDs are saved. */
  afterPlanCreated?: (id: string) => void
}

export const artifactOf = (h: Handoff): Fixture => JSON.parse(Buffer.from(h.artifact, 'base64').toString('utf8'))

export function note(h: Handoff, at: Date, by: string, action: string, detail = ''): Handoff {
  h.activity.push({ at: at.toISOString(), by, action, detail })
  if (h.activity.length > 100) h.activity.splice(0, h.activity.length - 100)
  return h
}

const B64 = /^[A-Za-z0-9+/]+={0,2}$/

export class Handoffs {
  readonly deps: ServiceDeps

  constructor(deps: ServiceDeps) {
    this.deps = deps
    for (const step of PLAN) {
      if (PROFILES[step.key] !== step.for) throw new Error(`examples/board-plan.json: ${step.key} is for ${step.for}, expected ${PROFILES[step.key]}`)
    }
  }

  private get store() { return this.deps.store }
  private now() { return this.deps.now() }

  /** A participant's handoff, or 404 for anyone else: a stranger can't tell it exists. */
  private mine(caller: Person, id: string): Handoff {
    const h = this.store.get(id)
    if (!h || (h.sender !== caller.handle && h.recipient !== caller.handle)) throw new HttpError(404, 'not_found', 'No such handoff.')
    return h
  }

  registerKey(caller: Person, publicKey: unknown) {
    if (typeof publicKey !== 'string' || !B64.test(publicKey) || Buffer.from(publicKey, 'base64').length !== 32) {
      throw new HttpError(400, 'invalid_key', 'publicKey is a raw 32-byte Ed25519 key, base64.')
    }
    this.store.setKey(caller.handle, publicKey)
    return { handle: caller.handle, publicKey }
  }

  offer(caller: Person, input: Partial<OfferInput>): { status: number; handoff: Handoff } {
    const o = this.validShape(input)
    const text = offerText({ ...o, sender: caller.handle })
    const offerDigest = sha256(text)

    const existing = this.store.get(o.id)
    if (existing) {
      if (existing.sender === caller.handle && existing.offerDigest === offerDigest) return { status: 200, handoff: existing }
      throw new HttpError(409, 'offer_conflict', 'This offer ID is taken by different content. Make a new ID for a new offer.')
    }

    const bytes = Buffer.from(o.artifact, 'base64')
    if (sha256(bytes) !== o.artifactDigest) throw new HttpError(400, 'digest_mismatch', 'artifactDigest isn’t the digest of the artifact.')
    let fixture: Fixture
    try { fixture = JSON.parse(bytes.toString('utf8')) } catch { throw new HttpError(400, 'invalid_artifact', 'The artifact isn’t JSON.') }
    if (!sameJSON(fixture, T17)) throw new HttpError(422, 'fixture_only', 'Only the synthetic T-17 fixture can be handed off until recipient keys and encrypted envelopes exist.')
    if (o.ticket !== fixture.ticket) throw new HttpError(400, 'ticket_mismatch', 'ticket doesn’t match the artifact.')
    if (o.sourceRevision !== revisionOf(fixture.source)) throw new HttpError(400, 'revision_mismatch', 'sourceRevision isn’t the digest of the artifact’s source.')

    const recipient = this.store.person(o.recipient)
    if (!recipient || recipient.handle === caller.handle) throw new HttpError(400, 'invalid_recipient', 'Send the offer to another person on the team.')
    if (this.deps.agents[o.agent] !== recipient.handle) throw new HttpError(400, 'invalid_agent', `${o.agent} isn’t ${recipient.handle}’s agent.`)

    const now = this.now()
    const expires = new Date(o.expiresAt)
    if (Number.isNaN(expires.getTime()) || expires.toISOString() !== o.expiresAt) throw new HttpError(400, 'invalid_expiry', 'expiresAt is an ISO 8601 time in UTC with milliseconds.')
    if (expires <= now) throw new HttpError(400, 'offer_expired', 'This offer has already expired.')
    if (expires.getTime() - now.getTime() > MAX_OFFER_SECONDS * 1000) throw new HttpError(400, 'invalid_expiry', `An offer waits ${MAX_OFFER_SECONDS / 60} minutes at most.`)

    const key = this.store.key(caller.handle)
    if (!key) throw new HttpError(403, 'key_not_registered', 'Register this device’s signing key first.')
    const publicKey = createPublicKey({ key: { kty: 'OKP', crv: 'Ed25519', x: Buffer.from(key, 'base64').toString('base64url') }, format: 'jwk' })
    if (!verify(null, Buffer.from(text), publicKey, Buffer.from(o.signature, 'base64'))) {
      throw new HttpError(401, 'bad_signature', 'The offer’s signature doesn’t match the sender’s registered key.')
    }

    const handoff: Handoff = {
      id: o.id,
      version: 1,
      state: 'offered',
      sender: caller.handle,
      recipient: recipient.handle,
      agent: o.agent,
      ticket: o.ticket,
      offerDigest,
      signature: o.signature,
      artifact: o.artifact,
      artifactDigest: o.artifactDigest,
      sourceRevision: o.sourceRevision,
      scope: fixture.scope,
      expiresAt: o.expiresAt,
      decidedAt: null,
      runDeadline: null,
      plan: null,
      tasks: null,
      claims: {},
      candidate: null,
      review: null,
      approvalHeld: false,
      approval: null,
      workspaces: [],
      stopReason: null,
      failure: null,
      activity: [],
      createdAt: now.toISOString(),
      updatedAt: now.toISOString(),
    }
    note(handoff, now, caller.handle, 'Offered', `${o.ticket} to ${o.agent} · ${offerDigest}`)
    try {
      this.store.insert(handoff)
    } catch {
      // Another request with this ID landed first: answer as a retry would.
      return this.offer(caller, input)
    }
    this.deps.log('offer.created', { id: o.id, sender: caller.handle, recipient: recipient.handle })
    return { status: 201, handoff }
  }

  private validShape(input: Partial<OfferInput>): OfferInput {
    const fields = ['id', 'recipient', 'agent', 'ticket', 'sourceRevision', 'artifact', 'artifactDigest', 'expiresAt', 'signature'] as const
    for (const field of fields) {
      if (typeof input[field] !== 'string' || !input[field]) throw new HttpError(400, 'invalid_offer', `${field} is required.`)
    }
    const o = input as OfferInput
    if (!/^[A-Za-z0-9_-]{8,40}$/.test(o.id)) throw new HttpError(400, 'invalid_offer', 'id is 8 to 40 letters, digits, - or _.')
    if (!B64.test(o.artifact) || !B64.test(o.signature)) throw new HttpError(400, 'invalid_offer', 'artifact and signature are base64.')
    if (o.artifact.length > 64 * 1024) throw new HttpError(413, 'too_large', 'The artifact is too large.')
    return o
  }

  /** The plan for one handoff: the repository's plan, assigned to this board's worker profiles. */
  planFor(h: Handoff): { key: string; channel: string; tasks: TaskInBatch[] } {
    const { crew } = this.deps
    return {
      // One plan per accepted offer: the same key, and the same tasks, on every retry.
      key: `relay-${h.id}-${h.offerDigest.slice(7, 23)}`,
      channel: crew.channel,
      tasks: PLAN.map((step) => ({
        key: step.key,
        text: step.text,
        labels: { ...step.labels, handoff: h.id },
        ...(step.needs ? { needs: step.needs } : {}),
        for: crew.actors[step.key],
      })),
    }
  }

  async decide(caller: Person, id: string, decision: unknown): Promise<Handoff> {
    if (decision !== 'accept' && decision !== 'decline') throw new HttpError(400, 'invalid_decision', 'decision is accept or decline.')
    const h = this.mine(caller, id)
    if (h.recipient !== caller.handle) throw new HttpError(403, 'not_recipient', 'Only the recipient decides on an offer.')
    this.expireOffer(id)
    const now = this.now()
    const { handoff } = this.store.update(id, (x) => {
      if (x.state !== 'offered') return null
      x.decidedAt = now.toISOString()
      if (decision === 'decline') {
        x.state = 'declined'
        return note(x, now, caller.handle, 'Declined', x.ticket)
      }
      x.state = 'accepted'
      x.runDeadline = new Date(now.getTime() + x.scope.maxSeconds * 1000).toISOString()
      // The intent comes first: if the process dies after Board answers, the retry sends this same plan.
      x.plan = this.planFor(x)
      return note(x, now, caller.handle, 'Accepted', `${x.agent} may work until ${x.runDeadline} · one disposable copy · no production`)
    })
    // A repeated decision answers the handoff as it is; a different one is a conflict.
    const made = handoff.decidedAt ? (handoff.state === 'declined' ? 'decline' : 'accept') : null
    if (!made) {
      throw handoff.state === 'expired'
        ? new HttpError(409, 'offer_expired', 'This offer expired before a decision.')
        : new HttpError(409, 'offer_withdrawn', 'The sender withdrew this offer.')
    }
    if (made !== decision) throw new HttpError(409, 'already_decided', `This offer was already ${made === 'decline' ? 'declined' : 'accepted'}.`)
    if (made === 'accept') await this.ensurePlan(id)
    return this.store.get(id)!
  }

  /**
   * Makes the handoff's one Board plan, or finds it: `createMany` under the saved key answers the
   * tasks it made the first time. Safe to call any number of times.
   */
  async ensurePlan(id: string): Promise<void> {
    const h = this.store.get(id)
    if (!h?.plan || h.tasks || !['accepted', 'stopping'].includes(h.state)) return
    const { team } = this.deps.crew
    let roots
    try {
      roots = await team.tasks.createMany(h.plan.channel, h.plan.tasks, { id: h.plan.key })
    } catch (error) {
      this.deps.log('plan.retry_later', { id, code: boardCode(error) ?? 'error' })
      return
    }
    this.deps.afterPlanCreated?.(id)
    const tasks = { fix: roots[0]!.id, review: roots[1]!.id, approve: roots[2]!.id }
    const now = this.now()
    this.store.update(id, (x) => {
      if (x.tasks) return null
      x.tasks = tasks
      if (x.state === 'accepted') x.state = 'fixing'
      return note(x, now, 'Relay', 'Planned on Board', `fix #${tasks.fix} → review #${tasks.review} → approve #${tasks.approve}`)
    })
    this.deps.log('plan.created', { id, tasks })
  }

  get(caller: Person, id: string): Handoff {
    this.mine(caller, id)
    this.expireOffer(id)
    return this.store.get(id)!
  }

  list(caller: Person): Handoff[] {
    return this.store.forPerson(caller.handle)
  }

  async revoke(caller: Person, id: string): Promise<Handoff> {
    const h = this.mine(caller, id)
    if (h.sender !== caller.handle) throw new HttpError(403, 'not_sender', 'Only the sender revokes a handoff.')
    const now = this.now()
    const { handoff } = this.store.update(id, (x) => {
      if (x.state === 'offered') {
        x.state = 'revoked'
        x.stopReason = 'revoked'
        return note(x, now, caller.handle, 'Withdrew the offer')
      }
      if ([...RUNNING, 'awaiting_approval'].includes(x.state)) {
        x.state = 'stopping'
        x.stopReason = 'revoked'
        return note(x, now, caller.handle, 'Revoked access', 'Stopping work')
      }
      return null
    })
    if (handoff.state === 'stopping' || handoff.state === 'revoked') {
      this.deps.stops.abort(id, 'revoked')
      await this.stopWork(id)
      return this.store.get(id)!
    }
    throw new HttpError(409, 'finished', `This handoff is ${handoff.state}: there is nothing to revoke.`)
  }

  async approve(caller: Person, id: string, digest: unknown): Promise<Handoff> {
    const h = this.mine(caller, id)
    if (h.sender !== caller.handle) throw new HttpError(403, 'not_owner', 'Only the owner approves the reviewed change.')
    if (typeof digest !== 'string') throw new HttpError(400, 'invalid_approval', 'reviewedDigest is required.')
    const now = this.now()
    const { handoff } = this.store.update(id, (x) => {
      if (x.state !== 'awaiting_approval' || x.review?.verdict !== 'pass' || x.review.reviewedDigest !== digest) return null
      x.state = 'approving'
      x.approval = { digest, by: caller.handle, at: now.toISOString() }
      return note(x, now, caller.handle, 'Approved the preview', `${digest} · no deployment`)
    })
    if (handoff.approval) {
      if (handoff.approval.digest !== digest) throw new HttpError(409, 'stale_approval', 'This handoff was approved for another revision.')
      await this.deps.completeApproval(id)
      return this.store.get(id)!
    }
    if (handoff.state === 'awaiting_approval') throw new HttpError(409, 'stale_approval', 'That isn’t the reviewed revision. Reload and review the current one.')
    throw new HttpError(409, 'not_reviewed', `There is no reviewed revision to approve: this handoff is ${handoff.state}.`)
  }

  /** An offer past its deadline expires, whoever looks at it first. */
  private expireOffer(id: string) {
    const now = this.now()
    this.store.update(id, (x) => {
      if (x.state !== 'offered' || new Date(x.expiresAt) > now) return null
      x.state = 'expired'
      x.stopReason = 'expired'
      return note(x, now, 'Relay', 'Offer expired', 'No work started')
    })
  }

  /**
   * Stops a revoked or expired handoff: ends in-process work, cancels its Board tasks as their
   * owner, which fences every claim on them, and finishes once each workspace has stopped.
   */
  async stopWork(id: string): Promise<void> {
    let h = this.store.get(id)
    if (!h || h.state !== 'stopping') return
    if (!h.tasks && h.plan) await this.ensurePlan(id)
    h = this.store.get(id)!
    let canceled = true
    for (const [step, task] of Object.entries(h.tasks ?? {})) {
      try {
        await this.deps.crew.team.tasks.cancel(task, h.stopReason === 'expired' ? 'the grant expired' : 'revoked by the sender')
      } catch (error) {
        if (boardCode(error) !== 'task_finished') {
          canceled = false
          this.deps.log('stop.cancel_retry', { id, step, code: boardCode(error) ?? 'error' })
        }
      }
    }
    const now = this.now()
    const grace = h.runDeadline ? new Date(h.runDeadline).getTime() + 60_000 : 0
    this.store.update(id, (x) => {
      if (x.state !== 'stopping') return null
      const running = x.workspaces.filter((w) => !w.stopped)
      // A workspace a crashed worker left behind stops by its own timeout, the grant's length.
      if (!canceled || (running.length > 0 && now.getTime() < grace)) return null
      x.state = x.stopReason === 'expired' ? 'expired' : 'revoked'
      return note(x, now, 'Relay', 'Stopped', running.length ? 'Workspace stopped by its timeout' : 'Board tasks canceled · workspaces stopped')
    })
  }

  /** Background upkeep: deadlines, plans to finish, stops to confirm and approvals to record. */
  async sweep(): Promise<void> {
    const now = this.now()
    for (const h of this.store.inStates(['offered'])) this.expireOffer(h.id)
    for (const h of this.store.inStates(RUNNING)) {
      if (h.runDeadline && new Date(h.runDeadline) <= now) {
        this.store.update(h.id, (x) => {
          if (!RUNNING.includes(x.state)) return null
          x.state = 'stopping'
          x.stopReason = 'expired'
          return note(x, now, 'Relay', 'Grant expired', 'Stopping work')
        })
        this.deps.stops.abort(h.id, 'expired')
      }
    }
    for (const h of this.store.inStates(['accepted'])) await this.ensurePlan(h.id)
    for (const h of this.store.inStates(['stopping'])) await this.stopWork(h.id)
    for (const h of this.store.inStates(['approving'])) await this.deps.completeApproval(h.id)
  }
}

/** Where a handoff stands in fix → review → approve. */
export function stepOf(h: Handoff): 'offer' | 'plan' | 'fix' | 'review' | 'approve' | 'done' {
  if (h.state === 'approved') return 'done'
  if (h.review?.verdict === 'pass') return 'approve'
  if (h.candidate) return 'review'
  if (h.tasks) return 'fix'
  if (h.decidedAt && h.state !== 'declined') return 'plan'
  return 'offer'
}

export type Snapshot = ReturnType<typeof snapshot>

/** What a participant sees: the state, the Board task IDs, and the result once there is one. */
export function snapshot(h: Handoff, store: Store, crew: Crew) {
  const candidate = h.candidate ? store.candidate(h.id, h.candidate) : null
  const expiresAt: string | null = h.state === 'offered' ? h.expiresAt : ([...RUNNING, 'stopping'] as State[]).includes(h.state) ? h.runDeadline : null
  return {
    id: h.id,
    version: h.version,
    state: h.state,
    step: stepOf(h),
    finished: FINISHED.includes(h.state),
    ticket: h.ticket,
    sender: h.sender,
    recipient: h.recipient,
    agent: h.agent,
    expiresAt,
    offerDigest: h.offerDigest,
    artifactDigest: h.artifactDigest,
    sourceRevision: h.sourceRevision,
    scope: h.scope,
    board: { where: crew.where, channel: h.plan?.channel ?? crew.channel, tasks: h.tasks },
    result: candidate
      ? {
          sourceRevision: candidate.sourceRevision,
          candidateDigest: candidate.digest,
          reviewedDigest: h.review?.reviewedDigest ?? null,
          verdict: h.review?.verdict ?? null,
          reason: h.review?.reason ?? null,
          path: candidate.path,
          line: artifactOf(h).line,
          source: candidate.source,
          diff: candidate.diff,
          checks: { fix: candidate.checks, review: h.review?.checks ?? null },
          previewUrl: null,
        }
      : null,
    approval: h.approval,
    stopReason: h.stopReason,
    failure: h.failure,
    transport: TRANSPORT,
    activity: h.activity.slice(-30),
  }
}
