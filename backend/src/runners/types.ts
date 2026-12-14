export type ExecResult = { exitCode: number; stdout: string; stderr: string }

export type ExecOptions = {
  /** Relative to the workspace root. */
  cwd?: string
  /** Added to a minimal environment. Nothing of the server's own environment reaches a command. */
  env?: Record<string, string>
  timeoutMs?: number
  signal?: AbortSignal
}

/**
 * A disposable place to run the example: a temporary directory on this machine, or a Vercel Sandbox.
 * The editable example lives in `repo/`, a Git checkout. Relay's own files live in `.relay/`, outside it.
 */
export interface Workspace {
  readonly id: string
  /** The absolute path of the workspace inside the runner. */
  readonly root: string
  write(files: Record<string, string>): Promise<void>
  read(path: string): Promise<string | null>
  exec(cmd: string, args: string[], options?: ExecOptions): Promise<ExecResult>
  stop(): Promise<void>
}

export type Role = 'fix' | 'review'

export interface Runner {
  readonly name: string
  open(role: Role, options: { handoffId: string; maxSeconds: number }): Promise<Workspace>
}
