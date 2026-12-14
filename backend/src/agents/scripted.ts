import type { Workspace } from '../runners/types.ts'
import type { FixAgent, FixBrief } from './types.ts'

export type Script =
  | 'correct' // message → text
  | 'later' // text, but with the wrong payload
  | 'scope' // the right fix, plus a file the scope doesn't allow
  | 'noop' // changes nothing
  | 'stall' // waits for `release()`, ignores cancellation, then writes the right fix

/**
 * A deterministic stand-in for the Droid, for tests and the offline demo. Each script is one way a
 * fixer can behave, good or bad, so the review gate is tested against all of them.
 */
export class ScriptedAgent implements FixAgent {
  readonly name: string
  script: Script
  private gate: Promise<void> = Promise.resolve()
  private open: () => void = () => {}
  /** Resolves when a `stall` run has started, so a test can act while it hangs. */
  started: Promise<void> = Promise.resolve()
  private markStarted: () => void = () => {}

  constructor(script: Script = 'correct') {
    this.script = script
    this.name = `scripted:${script}`
    this.reset()
  }

  reset() {
    this.gate = new Promise((resolve) => { this.open = resolve })
    this.started = new Promise((resolve) => { this.markStarted = resolve })
  }

  release() { this.open() }

  async fix(ws: Workspace, brief: FixBrief, _signal: AbortSignal) {
    const file = `repo/${brief.path}`
    const source = (await ws.read(file)) ?? ''
    const fixed = source.replace('message: "Hello"', 'text: "Hello"')
    switch (this.script) {
      case 'correct':
        await ws.write({ [file]: fixed })
        break
      case 'later':
        await ws.write({ [file]: source.replace('message: "Hello"', 'text: "Later"') })
        break
      case 'scope':
        await ws.write({ [file]: fixed, 'repo/send.test.ts': 'export {}\n' })
        break
      case 'noop':
        break
      case 'stall':
        this.markStarted()
        await this.gate
        await ws.write({ [file]: fixed })
        break
    }
    return { summary: `${this.script} script` }
  }
}
