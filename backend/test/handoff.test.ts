import assert from 'node:assert/strict'
import { generateKeyPairSync } from 'node:crypto'
import { describe, it } from 'node:test'
import { PROFILES } from '../src/board.ts'
import { createApp } from '../src/app.ts'
import { accepted, setup } from './helpers.ts'

describe('a handoff from a failing example to an approved fix', () => {
  it('runs fix → review → approve through Board with two distinct workers, and records the owner’s approval', async () => {
    const h = await setup()
    const { id } = await accepted(h)

    await h.drive()
    const waiting = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(waiting.state, 'awaiting_approval')
    assert.equal(waiting.step, 'approve')
    const tasks = waiting.board.tasks!
    assert.deepEqual(Object.keys(tasks).sort(), ['approve', 'fix', 'review'])

    // The reviewed revision is the one-line change, and the reviewer's checks are attached.
    const result = waiting.result!
    assert.equal(result.verdict, 'pass')
    assert.equal(result.reviewedDigest, result.candidateDigest)
    assert.match(result.diff, /^-await client\.send\(\{ message: "Hello" \}\)$/m)
    assert.match(result.diff, /^\+await client\.send\(\{ text: "Hello" \}\)$/m)
    assert.equal(result.source.split('\n')[2], 'await client.send({ text: "Hello" })')
    assert.ok(result.checks.review!.every((c: { ok: boolean }) => c.ok))
    assert.ok(result.checks.review!.some((c: { name: string; detail: string }) => c.name === 'fixture_case_3' && c.detail.includes('payload_mismatch')))

    // Board: the fix and review were claimed and settled by different profiles; approval waits for the owner.
    assert.equal((await h.task(tasks.fix)).state, 'completed')
    assert.equal((await h.task(tasks.review)).state, 'completed')
    const hold = await h.task(tasks.approve)
    assert.equal(hold.state, 'blocked')
    const fixBy = new Set((await h.thread(tasks.fix)).slice(1).map((m) => m.by))
    const reviewBy = new Set((await h.thread(tasks.review)).slice(1).map((m) => m.by))
    assert.deepEqual([...fixBy], [h.crew.actors.fix])
    assert.deepEqual([...reviewBy], [h.crew.actors.review])
    assert.notEqual(h.crew.actors.fix, h.crew.actors.review)
    assert.ok(h.crew.actors.fix.endsWith(`+${PROFILES.fix}`))

    // Each step had its own workspace, and every one of them stopped.
    assert.deepEqual(h.runner.opened.map((w) => [w.role, w.stopped]), [['fix', true], ['review', true]])

    const approved = await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: result.reviewedDigest })
    assert.equal(approved.status, 200)
    assert.equal(approved.body.state, 'approved')
    assert.equal((await h.task(tasks.approve)).state, 'completed')
    assert.equal((await h.thread(tasks.approve)).at(-1)!.by, h.crew.actors.approve)

    // Approving again is safe; approving another revision isn't.
    assert.equal((await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: result.reviewedDigest })).status, 200)
    assert.equal((await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: 'sha256:other' })).body.error!.code, 'stale_approval')
  })

  it('keeps code, diffs, keys, claim tokens and raw logs out of Board', async () => {
    const h = await setup()
    const { id } = await accepted(h)
    await h.drive()
    const snap = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: snap.result!.reviewedDigest })
    const texts: string[] = []
    for (const task of Object.values(snap.board.tasks!)) {
      for (const m of await h.thread(task)) texts.push(m.text)
      const view = await h.task(task)
      texts.push(String(view.result ?? ''), String(view.blocked?.reason ?? ''))
    }
    const board = texts.join('\n')
    for (const secret of ['client.send', 'message:', 'text:', '"Hello"', '@@', 'Bearer', ...Object.values(h.tokens), snap.offerDigest, h.keys.publicKey.export({ format: 'jwk' }).x!]) {
      assert.ok(!board.includes(secret), `Board must not carry ${secret}`)
    }
    assert.match(board, /candidate [0-9a-f]{12}/)
  })
})

describe('acceptance: retries make one plan', () => {
  it('answers a repeated offer and a repeated acceptance with the same handoff and three task IDs', async () => {
    const h = await setup()
    const body = h.offer()
    const first = await h.call('harsh', 'POST', '/v1/handoffs', body)
    const second = await h.call('harsh', 'POST', '/v1/handoffs', body)
    assert.equal(first.status, 201)
    assert.equal(second.status, 200)
    assert.equal(second.body.version, first.body.version)

    const a = await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'accept' })
    const b = await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'accept' })
    assert.equal(a.status, 200)
    assert.equal(b.status, 200)
    assert.deepEqual(b.body.board.tasks, a.body.board.tasks)
    const listed = await h.crew.team.tasks.list({ channel: 'relay', state: 'all', label: { handoff: body.id } })
    assert.equal(listed.tasks.length, 3)
    assert.deepEqual(listed.tasks.map((t) => t.message.id).sort(), Object.values(a.body.board.tasks!).sort())
  })

  it('rejects an offer ID reused for different content', async () => {
    const h = await setup()
    const body = h.offer()
    assert.equal((await h.call('harsh', 'POST', '/v1/handoffs', body)).status, 201)
    const changed = h.offer({ id: body.id, expiresAt: new Date(h.clock.now + 5 * 60_000).toISOString() })
    const conflict = await h.call('harsh', 'POST', '/v1/handoffs', changed)
    assert.equal(conflict.status, 409)
    assert.equal(conflict.body.error!.code, 'offer_conflict')
  })

  it('resumes the same plan after a crash between Board’s answer and saving its IDs', async () => {
    const h = await setup()
    const body = h.offer()
    await h.call('harsh', 'POST', '/v1/handoffs', body)
    let crashes = 1
    h.app.service.deps.afterPlanCreated = () => { if (crashes-- > 0) throw new Error('process died') }
    const crashed = await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'accept' })
    assert.equal(crashed.status, 500)
    assert.equal(h.app.store.get(body.id)!.state, 'accepted')
    assert.equal(h.app.store.get(body.id)!.tasks, null)

    // A new process on the same store and board.
    h.app.store.close()
    const again = await createApp(h.config, { crew: h.crew, runner: h.runner, agent: h.agent, now: () => new Date(h.clock.now), log: () => {}, pollMs: 25 })
    await again.service.sweep()
    const resumed = again.store.get(body.id)!
    assert.equal(resumed.state, 'fixing')
    const listed = await h.crew.team.tasks.list({ channel: 'relay', state: 'all', label: { handoff: body.id } })
    assert.equal(listed.tasks.length, 3)
    assert.deepEqual(listed.tasks.map((t) => t.message.id).sort(), Object.values(resumed.tasks!).sort())
    again.close()
  })
})

describe('acceptance: nothing runs without a live grant', () => {
  it('starts no worker for a declined offer', async () => {
    const h = await setup()
    const body = h.offer()
    await h.call('harsh', 'POST', '/v1/handoffs', body)
    const declined = await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'decline' })
    assert.equal(declined.body.state, 'declined')
    assert.equal((await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'decline' })).status, 200)
    assert.equal((await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'accept' })).body.error!.code, 'already_decided')
    await h.drive()
    assert.equal(h.runner.opened.length, 0)
    assert.equal((await h.crew.team.tasks.list({ channel: 'relay', state: 'all', label: { handoff: body.id } })).tasks.length, 0)
  })

  it('expires an offer nobody accepted in time, and starts no worker', async () => {
    const h = await setup()
    const body = h.offer({ expiresAt: new Date(h.clock.now + 60_000).toISOString() })
    await h.call('harsh', 'POST', '/v1/handoffs', body)
    h.clock.now += 61_000
    await h.app.service.sweep()
    assert.equal((await h.call('harsh', 'GET', `/v1/handoffs/${body.id}`)).body.state, 'expired')
    const late = await h.call('rich', 'POST', `/v1/handoffs/${body.id}/decision`, { decision: 'accept' })
    assert.equal(late.status, 409)
    assert.equal(late.body.error!.code, 'offer_expired')
    await h.drive()
    assert.equal(h.runner.opened.length, 0)
    assert.equal((await h.crew.team.tasks.list({ channel: 'relay', state: 'all', label: { handoff: body.id } })).tasks.length, 0)
  })

  it('stops a revoked run: the workspace stops, Board work is canceled and late output is ignored', async () => {
    const h = await setup({ script: 'stall' })
    const { id } = await accepted(h)
    const working = h.app.workers.tick('fix')
    await h.agent.started

    const revoked = await h.call('harsh', 'POST', `/v1/handoffs/${id}/revoke`)
    assert.ok([200, 202].includes(revoked.status))
    assert.ok(['stopping', 'revoked'].includes(revoked.body.state))
    // The workspace stops now, while the agent is still busy.
    await new Promise((r) => setTimeout(r, 50))
    assert.equal(h.runner.opened[0]!.stopped, true)

    // The agent finishes late. Nothing it made is kept.
    h.agent.release()
    await working
    await h.drive()
    const after = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(after.state, 'revoked')
    assert.equal(after.result, null)
    const tasks = after.board.tasks!
    for (const step of ['fix', 'review', 'approve'] as const) assert.equal((await h.task(tasks[step])).state, 'canceled')
    assert.deepEqual(h.runner.opened.map((w) => w.role), ['fix'])
    assert.equal((await h.call('harsh', 'POST', `/v1/handoffs/${id}/revoke`)).status, 200)
  })

  it('stops a run when its grant’s time is up', async () => {
    const h = await setup({ script: 'stall' })
    const { id } = await accepted(h)
    const working = h.app.workers.tick('fix')
    await h.agent.started
    h.clock.now += 601_000
    await h.app.service.sweep()
    h.agent.release()
    await working
    await h.drive()
    const after = (await h.call('rich', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(after.state, 'expired')
    assert.equal(after.stopReason, 'expired')
    assert.equal(after.result, null)
    assert.equal(h.runner.opened[0]!.stopped, true)
  })
})

describe('acceptance: only a passing review unlocks approval', () => {
  it('rejects a fix whose `text` carries "Later"', async () => {
    const h = await setup({ script: 'later' })
    const { id } = await accepted(h)
    await h.drive()
    const snap = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(snap.state, 'rejected')
    assert.equal(snap.result!.verdict, 'reject')
    assert.equal(snap.result!.reviewedDigest, null)
    assert.match(snap.result!.reason!, /^captures_hello: patched: payload_mismatch/)
    const tasks = snap.board.tasks!
    assert.equal((await h.task(tasks.review)).state, 'failed')
    assert.equal((await h.task(tasks.approve)).state, 'waiting')
    const approval = await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: snap.result!.candidateDigest })
    assert.equal(approval.body.error!.code, 'not_reviewed')
  })

  it('rejects a fix that edits a file outside its scope', async () => {
    const h = await setup({ script: 'scope' })
    const { id } = await accepted(h)
    await h.drive()
    const snap = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(snap.state, 'rejected')
    assert.match(snap.result!.reason!, /^in_scope: out of scope: A send\.test\.ts/)
  })

  it('fails the fix step when the agent changes nothing', async () => {
    const h = await setup({ script: 'noop' })
    const { id } = await accepted(h)
    await h.drive()
    const snap = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(snap.state, 'failed')
    assert.equal(snap.failure, 'fix: no_change')
    assert.equal((await h.task(snap.board.tasks!.fix)).state, 'failed')
  })

  it('discards a review whose claim was lost, and approves only after a fresh review', async () => {
    const h = await setup()
    const { id } = await accepted(h)
    await h.app.workers.tick('fix')
    let lose = true
    h.app.workers.deps.beforeSettle = async (step, _id, claim) => {
      // Another process ends the claim (its lease ran out, say) before this one settles.
      if (step === 'review' && lose) {
        lose = false
        await h.crew.workers.review.tasks.held(claim.task.id, { epoch: claim.epoch, token: claim.token }).release()
      }
    }
    await h.app.workers.tick('review')
    const lost = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(lost.state, 'reviewing')
    assert.equal(lost.result!.reviewedDigest, null)
    assert.equal((await h.task(lost.board.tasks!.approve)).state, 'waiting')
    assert.equal((await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: lost.result!.candidateDigest })).body.error!.code, 'not_reviewed')
    assert.ok(h.events.some((e) => e.event === 'review.discarded'))

    await h.drive()
    const reviewed = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    assert.equal(reviewed.state, 'awaiting_approval')
    assert.equal((await h.call('harsh', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: reviewed.result!.reviewedDigest })).body.state, 'approved')
  })
})

describe('acceptance: the sender closes the app and comes back', () => {
  it('resumes by handoff ID in a new process and approves the exact reviewed revision', async () => {
    const h = await setup()
    const { id } = await accepted(h)
    await h.drive()
    const before = (await h.call('harsh', 'GET', `/v1/handoffs/${id}`)).body
    h.app.store.close()

    const reopened = await createApp(h.config, { crew: h.crew, runner: h.runner, agent: h.agent, now: () => new Date(h.clock.now), log: () => {}, pollMs: 25 })
    const get = async () => (await reopened.handle(new Request(`http://relay.test/v1/handoffs/${id}`, { headers: { authorization: `Bearer ${h.tokens.harsh}` } }))).json() as Promise<typeof before>
    const resumed = await get()
    assert.equal(resumed.version, before.version)
    assert.equal(resumed.state, 'awaiting_approval')
    assert.equal(resumed.result!.reviewedDigest, before.result!.reviewedDigest)
    const response = await reopened.handle(new Request(`http://relay.test/v1/handoffs/${id}/approve`, {
      method: 'POST',
      headers: { authorization: `Bearer ${h.tokens.harsh}`, 'content-type': 'application/json' },
      body: JSON.stringify({ reviewedDigest: resumed.result!.reviewedDigest }),
    }))
    assert.equal(((await response.json()) as typeof before).state, 'approved')
    reopened.close()
  })
})

describe('who may do what', () => {
  it('authenticates every call and lets each person act only in their role', async () => {
    const h = await setup()
    assert.equal((await h.call(null, 'GET', '/v1/handoffs')).status, 401)
    const { id } = await accepted(h)
    assert.equal((await h.call('eve', 'GET', `/v1/handoffs/${id}`)).status, 404)
    assert.equal((await h.call('rich', 'GET', `/v1/handoffs/${id}`)).status, 200)
    assert.equal((await h.call('harsh', 'POST', `/v1/handoffs/${id}/decision`, { decision: 'accept' })).body.error!.code, 'not_recipient')
    assert.equal((await h.call('rich', 'POST', `/v1/handoffs/${id}/revoke`)).body.error!.code, 'not_sender')
    assert.equal((await h.call('rich', 'POST', `/v1/handoffs/${id}/approve`, { reviewedDigest: 'x' })).body.error!.code, 'not_owner')
  })

  it('checks the sender’s registered key, the recipient, the agent and the fixture', async () => {
    const h = await setup()
    const stranger = generateKeyPairSync('ed25519').privateKey
    const forged = await h.call('harsh', 'POST', '/v1/handoffs', h.offer({}, stranger))
    assert.equal(forged.body.error!.code, 'bad_signature')
    assert.equal((await h.call('eve', 'POST', '/v1/handoffs', h.offer())).body.error!.code, 'key_not_registered')
    assert.equal((await h.call('harsh', 'POST', '/v1/handoffs', h.offer({ agent: 'nova', recipient: 'eve' }))).body.error!.code, 'invalid_agent')
    assert.equal((await h.call('harsh', 'POST', '/v1/handoffs', h.offer({ recipient: 'harsh' }))).body.error!.code, 'invalid_recipient')
    const other = Buffer.from(JSON.stringify({ ticket: 'T-99', source: 'rm -rf /' }))
    const { sha256 } = await import('../src/util.ts')
    assert.equal((await h.call('harsh', 'POST', '/v1/handoffs', h.offer({ artifact: other.toString('base64'), artifactDigest: sha256(other) }))).body.error!.code, 'fixture_only')
    assert.equal((await h.call('harsh', 'POST', '/v1/handoffs', h.offer({ artifactDigest: sha256('x') }))).body.error!.code, 'digest_mismatch')
    assert.equal((await h.call('harsh', 'POST', '/v1/handoffs', h.offer({ expiresAt: new Date(h.clock.now + 60 * 60_000).toISOString() }))).body.error!.code, 'invalid_expiry')
  })
})
