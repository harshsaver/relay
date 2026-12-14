import type { Workspace } from '../runners/types.ts'

export type FixBrief = {
  ticket: string
  path: string
  line: number
  sdk: string
  /** What the example did when the fix worker reproduced it. */
  failure: string
}

/** Edits `repo/` in a workspace. What it changed is read back from Git, never from what it says. */
export interface FixAgent {
  readonly name: string
  fix(ws: Workspace, brief: FixBrief, signal: AbortSignal): Promise<{ summary: string }>
}
