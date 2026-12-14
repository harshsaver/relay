import type { Workspace } from '../runners/types.ts'
import type { FixAgent, FixBrief } from './types.ts'

export type DroidOptions = {
  /** Install the CLI in the workspace first (a Sandbox). Off for a machine that has `droid`. */
  install?: boolean
  /** Pinned so every run uses the same CLI. */
  version?: string
  model?: string
  /** Environment for `droid` on this machine, such as `HOME` for its login. Never sent to a Sandbox. */
  env?: Record<string, string>
  timeoutMs?: number
}

export const prompt = (brief: FixBrief) =>
  [
    `Ticket ${brief.ticket}. ${brief.path} is a documentation example for ${brief.sdk}.`,
    `Running it fails on line ${brief.line}: ${brief.failure}`,
    `Repair line ${brief.line} of ${brief.path} so the example sends the same message with the field the SDK requires.`,
    `Edit only ${brief.path}, and only line ${brief.line}. Don't create, delete or rename files, run the example, install packages or use the network.`,
  ].join('\n')

/**
 * A Factory Droid, headless (`droid exec`), working in the workspace's checkout. Low autonomy lets it
 * edit files and nothing more. Relay reads what it changed back from Git.
 */
export class DroidAgent implements FixAgent {
  readonly name = 'factory-droid'
  readonly options: DroidOptions

  constructor(options: DroidOptions = {}) {
    this.options = options
  }

  async fix(ws: Workspace, brief: FixBrief, signal: AbortSignal) {
    const { install = false, version = '1.33.0', model, env = {}, timeoutMs = 300_000 } = this.options
    if (install) {
      const setup = await ws.exec('npm', ['install', '-g', '--no-fund', '--no-audit', `droid@${version}`], { timeoutMs: 120_000, signal })
      if (setup.exitCode !== 0) throw new Error(`couldn't install droid: exit ${setup.exitCode}`)
    }
    const args = ['exec', '--auto', 'low', '--cwd', `${ws.root}/repo`, '--no-telemetry', '--output-format', 'json']
    if (model) args.push('--model', model)
    args.push(prompt(brief))
    const run = await ws.exec('droid', args, { cwd: 'repo', env, timeoutMs, signal })
    // `--output-format json` ends with one result object. Only its status leaves this function: the
    // agent's own words stay out of Board and out of the logs.
    let result: { subtype?: string; error_code?: string; num_turns?: number } = {}
    try { result = JSON.parse(run.stdout.trim().split('\n').at(-1) ?? '{}') } catch {}
    if (run.exitCode !== 0 || result.subtype !== 'success') {
      throw new Error(`droid exited ${run.exitCode}${result.error_code ? ` (${result.error_code})` : ''}`)
    }
    return { summary: `droid exec · ${result.num_turns ?? '?'} turns` }
  }
}
