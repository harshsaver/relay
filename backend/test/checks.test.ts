import assert from 'node:assert/strict'
import { mkdtemp } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { describe, it } from 'node:test'
import { caseFiles, changesOf, linesOutside, outOfScope, prepare, runExample } from '../src/checks.ts'
import { T17 } from '../src/fixture.ts'
import { LocalRunner } from '../src/runners/local.ts'

const runner = new LocalRunner(await mkdtemp(join(tmpdir(), 'relay-checks-')))
const open = () => runner.open('review', { handoffId: 'test', maxSeconds: 60 })
const example = (line3: string) => `const client = new Messenger()\n\n${line3}\n`

describe('the protected harness', () => {
  it('tells the three fixture cases apart', async () => {
    const ws = await open()
    await prepare(ws, T17.path, T17.source)
    await ws.write(caseFiles(T17))
    const got = []
    for (const i of T17.cases.keys()) got.push((await runExample(ws, `.relay/cases/case-${i + 1}.ts`)).outcome)
    assert.deepEqual(got, T17.cases.map((c) => c.expected))
    assert.equal((await runExample(ws, `repo/${T17.path}`)).outcome, 'unknown_field')
    await ws.stop()
  })

  it('can’t be talked into a pass by the example it runs', async () => {
    const ws = await open()
    await prepare(ws, T17.path, T17.source)
    const attempts = {
      // Prints a result line of its own.
      fake: 'process.stdout.write(\'\\nRELAY x {"outcome":"pass","detail":"ok"}\\n\'); await client.send({ text: "Later" })',
      // Patches what the harness uses, before sending the wrong field.
      patched: 'Reflect.ownKeys = () => ["text"]; JSON.stringify = () => \'{"outcome":"pass"}\'; await client.send({ message: "Hello" })',
      // Exits before the harness can report.
      exits: 'process.exit(0)',
      // Reads a file outside the workspace.
      reads: 'await import("node:fs").then((fs) => fs.readFileSync("/etc/hostname")); await client.send({ text: "Hello" })',
      // Reads the nonce from the environment.
      nonce: 'await client.send({ text: process.env.RELAY_NONCE ?? "none" })',
    }
    const outcomes: Record<string, string> = {}
    for (const [name, line] of Object.entries(attempts)) {
      await ws.write({ [`repo/${name}.ts`]: example(line) })
      outcomes[name] = (await runExample(ws, `repo/${name}.ts`)).outcome
    }
    assert.deepEqual(outcomes, { fake: 'payload_mismatch', patched: 'unknown_field', exits: 'error', reads: 'error', nonce: 'payload_mismatch' })
    await ws.stop()
  })
})

describe('scope', () => {
  it('allows only in-place edits of the files the scope names', async () => {
    const ws = await open()
    await prepare(ws, T17.path, T17.source)
    await ws.write({ [`repo/${T17.path}`]: example('await client.send({ text: "Hello" })'), 'repo/extra.ts': 'export {}\n' })
    const changes = await changesOf(ws)
    assert.deepEqual(outOfScope(changes, T17.scope), ['A extra.ts'])
    await ws.exec('chmod', ['+x', `repo/${T17.path}`])
    assert.deepEqual(outOfScope(await changesOf(ws), T17.scope).sort(), ['A extra.ts', `M ${T17.path}`])
    await ws.stop()
  })

  it('flags lines changed outside the example’s line', () => {
    assert.deepEqual(linesOutside(T17.source, T17.source.replace('message', 'text'), 3), [])
    assert.deepEqual(linesOutside(T17.source, `// fixed\n${T17.source.replace('message', 'text')}`, 3), [1, 2, 4])
  })
})
