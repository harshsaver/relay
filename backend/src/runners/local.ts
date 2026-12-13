import { spawn } from 'node:child_process'
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { dirname, join, resolve, sep } from 'node:path'
import type { ExecOptions, ExecResult, Role, Runner, Workspace } from './types.ts'

const MAX_OUTPUT = 256 * 1024

/**
 * A temporary directory on this machine. For tests and offline development: it isolates files,
 * not processes, so the review gate (Node's permission model, a fresh checkout) is what keeps
 * an example from reading anything else. Live runs use the Vercel Sandbox runner.
 */
export class LocalRunner implements Runner {
  readonly name = 'local'
  readonly base: string
  /** Every workspace this runner opened, and whether it stopped: tests read it. */
  readonly opened: { id: string; role: Role; handoffId: string; stopped: boolean }[] = []

  constructor(base = tmpdir()) {
    this.base = base
  }

  async open(role: Role, { handoffId }: { handoffId: string; maxSeconds: number }): Promise<Workspace> {
    await mkdir(this.base, { recursive: true })
    const root = await mkdtemp(join(this.base, `relay-${role}-`))
    const record = { id: `local:${root.split(sep).pop()}`, role, handoffId, stopped: false }
    this.opened.push(record)
    return new LocalWorkspace(record.id, root, () => { record.stopped = true })
  }
}

class LocalWorkspace implements Workspace {
  readonly id: string
  readonly root: string
  readonly onStop: () => void
  readonly children = new Set<ReturnType<typeof spawn>>()
  stopped = false

  constructor(id: string, root: string, onStop: () => void) {
    this.id = id
    this.root = root
    this.onStop = onStop
  }

  private inside(path: string) {
    const full = resolve(this.root, path)
    if (full !== this.root && !full.startsWith(this.root + sep)) throw new Error(`${path} is outside the workspace`)
    return full
  }

  async write(files: Record<string, string>) {
    if (this.stopped) throw new Error('workspace stopped')
    for (const [path, content] of Object.entries(files)) {
      const full = this.inside(path)
      await mkdir(dirname(full), { recursive: true })
      await writeFile(full, content)
    }
  }

  async read(path: string) {
    try { return await readFile(this.inside(path), 'utf8') } catch { return null }
  }

  exec(cmd: string, args: string[], options: ExecOptions = {}): Promise<ExecResult> {
    if (this.stopped) return Promise.reject(new Error('workspace stopped'))
    return new Promise((done, fail) => {
      const child = spawn(cmd, args, {
        cwd: this.inside(options.cwd ?? '.'),
        env: { PATH: process.env.PATH ?? '/usr/bin:/bin', HOME: this.root, LANG: 'C.UTF-8', ...options.env },
        stdio: ['ignore', 'pipe', 'pipe'],
        signal: options.signal,
        timeout: options.timeoutMs,
        killSignal: 'SIGKILL',
      })
      this.children.add(child)
      let stdout = ''
      let stderr = ''
      child.stdout.on('data', (d) => { if (stdout.length < MAX_OUTPUT) stdout += d })
      child.stderr.on('data', (d) => { if (stderr.length < MAX_OUTPUT) stderr += d })
      child.on('error', (error) => { this.children.delete(child); fail(error) })
      child.on('close', (code, signal) => {
        this.children.delete(child)
        done({ exitCode: code ?? (signal ? 128 : 1), stdout, stderr })
      })
    })
  }

  async stop() {
    if (this.stopped) return
    this.stopped = true
    for (const child of this.children) child.kill('SIGKILL')
    await rm(this.root, { recursive: true, force: true })
    this.onStop()
  }
}
