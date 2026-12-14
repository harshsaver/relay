/**
 * `relay`: the second client. Rich accepts from here while Harsh's phone sends and approves; it can
 * also send an offer itself, to test without a phone.
 *
 *   node src/cli.ts admin token <handle>        make a session token (prints it once)
 *   node src/cli.ts admin people                list who can sign in
 *   node src/cli.ts me | inbox | show <id> | watch <id>
 *   node src/cli.ts accept <id> | decline <id> | revoke <id> | approve <id> [digest]
 *   node src/cli.ts offer [--to rich] [--agent nova] [--ttl 600] [--id <id>]
 *
 * HTTP commands read RELAY_URL and RELAY_TOKEN. `admin` commands open the store at RELAY_DATA.
 */
import { generateKeyPairSync, createPrivateKey, randomBytes, sign } from 'node:crypto'
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { configFromEnv } from './app.ts'
import { offerText } from './handoffs.ts'
import { Store } from './store.ts'
import { randomId, sha256 } from './util.ts'

const [command = 'help', ...args] = process.argv.slice(2)
const flag = (name: string, fallback: string) => {
  const i = args.indexOf(`--${name}`)
  return i >= 0 && args[i + 1] ? args[i + 1]! : fallback
}

async function call(method: string, path: string, body?: unknown) {
  const url = process.env.RELAY_URL
  const token = process.env.RELAY_TOKEN
  if (!url || !token) throw new Error('Set RELAY_URL and RELAY_TOKEN.')
  const response = await fetch(new URL(path, url), {
    method,
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  })
  const value = (await response.json()) as Record<string, unknown> & { error?: { code: string; message: string } }
  if (!response.ok) throw new Error(`${response.status} ${value.error?.code}: ${value.error?.message}`)
  return value
}

type Snap = { id: string; version: number; state: string; step: string; sender: string; recipient: string; agent: string; expiresAt: string | null; board: { tasks: Record<string, string> | null }; result: { candidateDigest: string; reviewedDigest: string | null; verdict: string | null; diff: string } | null; stopReason: string | null; failure: string | null }

const line = (s: Snap) =>
  `${s.id}  v${s.version}  ${s.state.padEnd(17)} ${s.sender} → ${s.agent} (${s.recipient})` +
  (s.board.tasks ? `  board #${s.board.tasks.fix} #${s.board.tasks.review} #${s.board.tasks.approve}` : '') +
  (s.expiresAt ? `  until ${s.expiresAt}` : '') +
  (s.result?.reviewedDigest ? `  reviewed ${s.result.reviewedDigest}` : '') +
  (s.failure ? `  ${s.failure}` : '')

function keyFile(handle: string) {
  return process.env.RELAY_KEY_FILE ?? join(homedir(), '.config', 'relay', `${handle}-ed25519.pem`)
}

async function main() {
  switch (command) {
    case 'admin': {
      const store = new Store(configFromEnv().dataFile)
      for (const person of configFromEnv().people) store.addPerson(person)
      if (args[0] === 'token' && args[1]) {
        const token = `relay_${randomBytes(24).toString('base64url')}`
        store.addToken(args[1], token)
        console.log(token)
      } else if (args[0] === 'people') {
        for (const p of store.people()) console.log(`${p.handle}\t${p.name}\tkey ${store.key(p.handle) ? 'registered' : 'none'}`)
      } else throw new Error('usage: admin token <handle> | admin people')
      store.close()
      return
    }
    case 'me': return console.log(await call('GET', '/v1/me'))
    case 'inbox': {
      const { handoffs } = (await call('GET', '/v1/handoffs')) as { handoffs: Snap[] }
      for (const h of handoffs) console.log(line(h))
      return
    }
    case 'show': {
      const s = (await call('GET', `/v1/handoffs/${args[0]}`)) as unknown as Snap
      console.log(JSON.stringify(s, null, 2))
      return
    }
    case 'watch': {
      let version = 0
      for (;;) {
        const s = (await call('GET', `/v1/handoffs/${args[0]}`)) as unknown as Snap
        if (s.version > version) { version = s.version; console.log(`${new Date().toISOString()}  ${line(s)}`) }
        if (['declined', 'expired', 'approved', 'rejected', 'failed', 'revoked'].includes(s.state)) return
        await new Promise((r) => setTimeout(r, 1_000))
      }
    }
    case 'accept':
    case 'decline':
      return console.log(line((await call('POST', `/v1/handoffs/${args[0]}/decision`, { decision: command })) as unknown as Snap))
    case 'revoke':
      return console.log(line((await call('POST', `/v1/handoffs/${args[0]}/revoke`)) as unknown as Snap))
    case 'approve': {
      let digest = args[1]
      if (!digest) {
        const s = (await call('GET', `/v1/handoffs/${args[0]}`)) as unknown as Snap
        if (!s.result?.reviewedDigest) throw new Error(`Nothing reviewed to approve: ${s.state}.`)
        console.log(s.result.diff)
        digest = s.result.reviewedDigest
      }
      return console.log(line((await call('POST', `/v1/handoffs/${args[0]}/approve`, { reviewedDigest: digest })) as unknown as Snap))
    }
    case 'offer': {
      const me = (await call('GET', '/v1/me')) as { handle: string; keyRegistered: boolean }
      const file = keyFile(me.handle)
      if (!existsSync(file)) {
        mkdirSync(dirname(file), { recursive: true, mode: 0o700 })
        writeFileSync(file, generateKeyPairSync('ed25519').privateKey.export({ format: 'pem', type: 'pkcs8' }), { mode: 0o600 })
      }
      const privateKey = createPrivateKey(readFileSync(file))
      const jwk = privateKey.export({ format: 'jwk' }) as { x: string }
      await call('PUT', '/v1/keys', { publicKey: Buffer.from(jwk.x, 'base64url').toString('base64') })
      const bytes = readFileSync(fileURLToPath(new URL('../../examples/t17.json', import.meta.url)))
      const fixture = JSON.parse(bytes.toString('utf8')) as { ticket: string; source: string }
      const offer = {
        id: flag('id', randomId('offer')),
        recipient: flag('to', 'rich'),
        agent: flag('agent', 'nova'),
        ticket: fixture.ticket,
        sourceRevision: sha256(fixture.source),
        artifact: bytes.toString('base64'),
        artifactDigest: sha256(bytes),
        expiresAt: new Date(Date.now() + Number(flag('ttl', '600')) * 1000).toISOString(),
      }
      const signature = sign(null, Buffer.from(offerText({ ...offer, sender: me.handle })), privateKey).toString('base64')
      return console.log(line((await call('POST', '/v1/handoffs', { ...offer, signature })) as unknown as Snap))
    }
    default:
      console.log(readFileSync(fileURLToPath(import.meta.url), 'utf8').split('*/')[0]!.replace('/**', '').replace(/^ \* ?/gm, '').trim())
  }
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : error)
  process.exit(1)
})
