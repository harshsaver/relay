import type { ClaimedTask } from '@vercel/board'
import type { FixAgent } from './agents/types.ts'
import { PROFILES, type Crew } from './board.ts'
import { apply, caseFiles, changesOf, diffOf, linesOutside, outOfScope, prepare, runExample } from './checks.ts'
import { candidateDigest, revisionOf } from './fixture.ts'
import { artifactOf, note, type Stops } from './handoffs.ts'
import type { Runner, Workspace } from './runners/types.ts'
import type { Handoff, ReviewCheck, StepKey, Store } from './store.ts'
import { boardCode, short, type Log } from './util.ts'

export type WorkerDeps = {
  store: Store
  crew: Crew
  runner: Runner
  agent: FixAgent
  stops: Stops
  log: Log
  now: () => Date
  /** Asked of each claim. Vercel's board gives 5 minutes at most; the local board 30 seconds at least. */
  leaseSeconds: number
  /** How often a running step rereads its handoff, to stop when it's revoked from another process. */
  pollMs: number
  /** For tests: runs after a step's work and before it settles its task. */
  beforeSettle?: (step: StepKey, handoffId: string, claim: ClaimedTask) => Promise<void>
}

/** Claims that only mean "not now": another worker has it, it waits, or it's over. */
const NOT_NOW = new Set(['task_claimed', 'task_waiting', 'task_blocked', 'task_finished', 'task_assigned'])

class StepFailure extends Error {
  readonly code: string
  constructor(code: string, message: string) {
    super(message)
    this.code = code
  }
}

/**
 * Keeps a claim alive: renews at a third of what's left, and aborts the step when the board says
 * the claim is over. Every write the step makes afterwards fails with `claim_lost` and changes nothing.
 */
function keepLease(first: ClaimedTask, seconds: number, onLost: () => void, log: Log) {
  let claim = first
  let timer: ReturnType<typeof setTimeout> | undefined
  let stopped = false
  const schedule = () => {
    if (stopped) return
    const left = new Date(claim.until).getTime() - Date.now()
    timer = setTimeout(renew, Math.max(1_000, left / 3))
    timer.unref?.()
  }
  const renew = async () => {
    try {
      claim = await claim.renew(seconds)
    } catch (error) {
      if (boardCode(error) === 'claim_lost') {
        log('lease.lost', { task: claim.task.id })
        stopped = true
        onLost()
        return
      }
      log('lease.renew_failed', { task: claim.task.id, code: boardCode(error) ?? 'error' })
    }
    schedule()
  }
  schedule()
  return {
    get current() { return claim },
    stop() { stopped = true; if (timer) clearTimeout(timer) },
  }
}

export class Workers {
  readonly deps: WorkerDeps
  /** Handoffs a step of this process is working on now. */
  private readonly busy = new Set<string>()
  private loops: (() => void)[] = []

  constructor(deps: WorkerDeps) {
    this.deps = deps
  }

  /** One pass of a role: takes every handoff waiting on it. Tests call it directly. */
  async tick(role: StepKey): Promise<void> {
    const states = { fix: ['fixing'], review: ['reviewing'], approve: ['awaiting_approval', 'approving'] } as const
    for (const h of this.deps.store.inStates([...states[role]])) {
      const key = `${role}:${h.id}`
      if (this.busy.has(key) || !h.tasks) continue
      this.busy.add(key)
      try {
        if (role === 'fix') await this.fix(h)
        else if (role === 'review') await this.review(h)
        else if (h.state === 'awaiting_approval' && !h.approvalHeld) await this.holdApproval(h)
        else if (h.state === 'approving') await this.completeApproval(h.id)
      } catch (error) {
        this.deps.log('worker.error', { role, id: h.id, message: error instanceof Error ? error.message : String(error) })
      } finally {
        this.busy.delete(key)
      }
    }
  }

  start(roles: StepKey[], everyMs = 1_000) {
    for (const role of roles) {
      let stopped = false
      const loop = async () => {
        while (!stopped) {
          await this.tick(role)
          await new Promise((r) => setTimeout(r, everyMs))
        }
      }
      void loop()
      this.loops.push(() => { stopped = true })
    }
  }

  stop() { for (const stop of this.loops) stop() }

  private async claim(step: StepKey, h: Handoff): Promise<ClaimedTask | null> {
    try {
      return await this.deps.crew.workers[step].tasks.claim(h.tasks![step], { lease: this.deps.leaseSeconds })
    } catch (error) {
      if (NOT_NOW.has(boardCode(error) ?? '')) return null
      throw error
    }
  }

  /**
   * Runs one claimed step: records the claim's epoch, keeps its lease, watches for a stop, gives it a
   * workspace, and stops that workspace however the step ends.
   */
  private async step(
    step: 'fix' | 'review',
    h: Handoff,
    work: (ctx: { claim: () => ClaimedTask; ws: Workspace; signal: AbortSignal; epoch: number }) => Promise<void>,
  ) {
    const { store, crew, runner, stops, log, now } = this.deps
    const state = step === 'fix' ? 'fixing' : 'reviewing'
    const claim = await this.claim(step, h)
    if (!claim) return
    const epoch = claim.epoch
    const fenced = store.update(h.id, (x) => {
      if (x.state !== state) return null
      x.claims[step] = epoch
      return note(x, now(), PROFILES[step], step === 'fix' ? 'Claimed the fix' : 'Claimed the review', `task #${claim.task.id}`)
    })
    if (!fenced.changed) {
      await claim.release().catch(() => {})
      return
    }

    const controller = new AbortController()
    stops.register(h.id, controller)
    const lease = keepLease(claim, this.deps.leaseSeconds, () => controller.abort(new Error('claim_lost')), log)
    const watch = setInterval(() => {
      const x = store.get(h.id)
      if (!x || x.state !== state || x.claims[step] !== epoch) controller.abort(new Error('stopped'))
    }, this.deps.pollMs)
    watch.unref?.()

    let ws: Workspace | undefined
    let stopping: Promise<void> | undefined
    const stopWorkspace = () => {
      stopping ??= (async () => {
        if (!ws) return
        const id = ws.id
        await ws.stop().catch((error) => log('workspace.stop_failed', { id, message: String(error) }))
        store.update(h.id, (x) => {
          const w = x.workspaces.find((w) => w.id === id)
          if (!w || w.stopped) return null
          w.stopped = true
          return note(x, now(), 'Relay', 'Workspace stopped', `${step} · ${runner.name}`)
        })
      })()
      return stopping
    }
    // A revoke or a lost lease stops the workspace now, not when the agent returns.
    controller.signal.addEventListener('abort', () => { void stopWorkspace() }, { once: true })

    try {
      await crew.workers[step].reply(claim.task.id, `${step} · claimed by ${PROFILES[step]} · opening a disposable ${runner.name} workspace`)
      ws = await runner.open(step, { handoffId: h.id, maxSeconds: h.scope.maxSeconds })
      const opened = ws
      store.update(h.id, (x) => {
        x.workspaces.push({ id: opened.id, role: step, stopped: false })
        return x
      })
      if (controller.signal.aborted) throw controller.signal.reason
      await work({ claim: () => lease.current, ws, signal: controller.signal, epoch })
    } catch (error) {
      if (controller.signal.aborted || boardCode(error) === 'claim_lost') {
        // Revoked, expired or lost: whatever the step made is discarded, and its task is not ours to settle.
        log(`${step}.discarded`, { id: h.id, reason: controller.signal.aborted ? String(controller.signal.reason?.message ?? 'aborted') : 'claim_lost' })
      } else {
        const code = error instanceof StepFailure ? error.code : 'error'
        const message = error instanceof Error ? error.message : String(error)
        log(`${step}.failed`, { id: h.id, code, message })
        await lease.current.fail(`${code}: ${message}`.slice(0, 900)).catch(() => {})
        store.update(h.id, (x) => {
          if (x.state !== state || x.claims[step] !== epoch) return null
          x.state = 'failed'
          x.failure = `${step}: ${code}`
          return note(x, now(), PROFILES[step], `${step === 'fix' ? 'Fix' : 'Review'} failed`, code)
        })
      }
    } finally {
      lease.stop()
      clearInterval(watch)
      stops.unregister(h.id, controller)
      await stopWorkspace()
    }
  }

  private fix(h: Handoff) {
    const { store, crew, agent, now, log } = this.deps
    return this.step('fix', h, async ({ claim, ws, signal, epoch }) => {
      const fixture = artifactOf(h)
      const file = `repo/${fixture.path}`
      const thread = claim().task.id
      await prepare(ws, fixture.path, fixture.source, signal)
      const before = await runExample(ws, file, signal)
      if (before.outcome === 'pass') throw new StepFailure('not_reproduced', 'the example already passes')
      await crew.workers.fix.reply(thread, `fix · reproduced the failure: ${before.outcome}`)

      await agent.fix(ws, { ticket: fixture.ticket, path: fixture.path, line: fixture.line, sdk: fixture.sdk, failure: before.detail }, signal)
      // An agent that returns after a revoke or a lost lease returns too late.
      signal.throwIfAborted()

      const diff = await diffOf(ws, signal)
      if (!diff.trim()) throw new StepFailure('no_change', 'the agent changed nothing')
      const source = (await ws.read(file)) ?? ''
      const after = await runExample(ws, file, signal)
      const digest = candidateDigest(h.sourceRevision, fixture.path, source)
      store.putCandidate({
        digest,
        handoffId: h.id,
        sourceRevision: h.sourceRevision,
        path: fixture.path,
        source,
        diff,
        checks: { before, after },
        agent: agent.name,
        workspace: ws.id,
        createdAt: now().toISOString(),
      })
      await crew.workers.fix.reply(thread, `fix · candidate ${short(digest)} · its own check: ${after.outcome} · sending to review`)

      await this.deps.beforeSettle?.('fix', h.id, claim())
      signal.throwIfAborted()
      await claim().complete(`candidate ${short(digest)} · check ${after.outcome}`)
      const advanced = store.update(h.id, (x) => {
        if (x.state !== 'fixing' || x.claims.fix !== epoch) return null
        x.state = 'reviewing'
        x.candidate = digest
        return note(x, now(), PROFILES.fix, 'Proposed a fix', `${digest} · ${agent.name}`)
      })
      if (!advanced.changed) log('fix.discarded', { id: h.id, reason: 'handoff moved on' })
    })
  }

  private review(h: Handoff) {
    const { store, crew, now, log } = this.deps
    return this.step('review', h, async ({ claim, ws, signal, epoch }) => {
      const thread = claim().task.id
      const fixture = artifactOf(h)
      const file = `repo/${fixture.path}`
      const candidate = h.candidate ? store.candidate(h.id, h.candidate) : null
      if (!candidate) throw new StepFailure('no_candidate', 'there is no candidate to review')

      const checks: ReviewCheck[] = []
      const check = (name: string, ok: boolean, detail: string) => { checks.push({ name, ok, detail }); return ok }
      const verdict = async (): Promise<boolean> => {
        if (!check('pinned_source', revisionOf(fixture.source) === h.sourceRevision && candidate.sourceRevision === h.sourceRevision, 'the source matches the offer’s revision')) return false
        await prepare(ws, fixture.path, fixture.source, signal)
        const original = await runExample(ws, file, signal)
        if (!check('original_fails', original.outcome === 'unknown_field', `original: ${original.outcome}`)) return false
        const applied = await apply(ws, candidate.diff, signal)
        if (!check('diff_applies', applied.ok, applied.ok ? 'applies to the pinned source' : applied.detail)) return false
        const outside = outOfScope(await changesOf(ws, signal), h.scope)
        if (!check('in_scope', outside.length === 0, outside.length ? `out of scope: ${outside.join(', ')}` : `only ${h.scope.write.join(', ')}`)) return false
        const source = (await ws.read(file)) ?? ''
        const lines = linesOutside(fixture.source, source, fixture.line)
        if (!check('one_line', lines.length === 0, lines.length ? `also changes line ${lines.join(', ')}` : `only line ${fixture.line}`)) return false
        const digest = candidateDigest(h.sourceRevision, fixture.path, source)
        if (!check('same_candidate', digest === candidate.digest, 'the diff rebuilds the proposed candidate')) return false
        const patched = await runExample(ws, file, signal)
        check('captures_hello', patched.outcome === 'pass', patched.outcome === 'pass' ? '`text` captures "Hello"' : `patched: ${patched.outcome}`)
        await ws.write(caseFiles(fixture))
        for (const [i, c] of fixture.cases.entries()) {
          const got = await runExample(ws, `.relay/cases/case-${i + 1}.ts`, signal)
          check(`fixture_case_${i + 1}`, got.outcome === c.expected, `${JSON.stringify(c.input)} → ${got.outcome}, expected ${c.expected}`)
        }
        return checks.every((c) => c.ok)
      }

      const passed = await verdict()
      const failed = checks.find((c) => !c.ok)
      await crew.workers.review.reply(thread, passed
        ? `review · pass · ${short(candidate.digest)} · ${checks.length} protected checks`
        : `review · rejected · ${failed?.name ?? 'unknown'}`)
      await this.deps.beforeSettle?.('review', h.id, claim())
      signal.throwIfAborted()
      if (passed) await claim().complete(`reviewed ${short(candidate.digest)} · ${checks.length} checks pass`)
      // A rejected review fails its task, and the approval that waits on it never becomes ready.
      else await claim().fail(`rejected: ${failed?.name ?? 'unknown'}`)
      const advanced = store.update(h.id, (x) => {
        if (x.state !== 'reviewing' || x.claims.review !== epoch) return null
        x.state = passed ? 'awaiting_approval' : 'rejected'
        x.review = {
          verdict: passed ? 'pass' : 'reject',
          reason: failed ? `${failed.name}: ${failed.detail}` : null,
          candidateDigest: candidate.digest,
          reviewedDigest: passed ? candidate.digest : null,
          checks,
          workspace: ws.id,
          at: now().toISOString(),
        }
        return note(x, now(), PROFILES.review, passed ? 'Review passed' : 'Review rejected', passed ? candidate.digest : failed?.name ?? '')
      })
      if (!advanced.changed) log('review.discarded', { id: h.id, reason: 'handoff moved on' })
    })
  }

  /** Holds the approval task for the owner: claimed by the approval handler, then blocked, which ends the claim. */
  private async holdApproval(h: Handoff) {
    const { store, crew, now } = this.deps
    const claim = await this.claim('approve', h)
    if (!claim) return
    const reviewed = h.review?.reviewedDigest ?? ''
    await crew.workers.approve.reply(claim.task.id, `approve · waiting for the owner’s decision on ${short(reviewed)}`)
    await claim.block(`awaiting the owner’s decision on ${short(reviewed)}`, { kind: 'awaiting_approval' })
    store.update(h.id, (x) => {
      if (x.approvalHeld) return null
      x.approvalHeld = true
      return note(x, now(), PROFILES.approve, 'Waiting for the owner', reviewed)
    })
  }

  /**
   * Records an approval the owner made: lifts the hold as the plan's owner, claims the task as the
   * approval handler and completes it. Nothing is deployed. Safe to repeat until it lands.
   */
  async completeApproval(id: string) {
    const { store, crew, now, log } = this.deps
    const h = store.get(id)
    if (!h || h.state !== 'approving' || !h.tasks || !h.approval) return
    const task = h.tasks.approve
    try {
      await crew.team.tasks.unblock(task)
    } catch (error) {
      if (boardCode(error) !== 'task_finished') log('approve.unblock', { id, code: boardCode(error) ?? 'error' })
    }
    let done = false
    try {
      const claim = await crew.workers.approve.tasks.claim(task, { lease: this.deps.leaseSeconds })
      await crew.workers.approve.reply(task, `approve · the owner approved ${short(h.approval.digest)} · not deployed`)
      await claim.complete(`approved ${short(h.approval.digest)} · no push, merge or deploy`)
      done = true
    } catch (error) {
      if (boardCode(error) === 'task_finished') done = true
      else log('approve.retry_later', { id, code: boardCode(error) ?? 'error' })
    }
    if (!done) return
    store.update(id, (x) => {
      if (x.state !== 'approving') return null
      x.state = 'approved'
      return note(x, now(), PROFILES.approve, 'Recorded the approval', `${x.approval?.digest} · not deployed`)
    })
  }
}
