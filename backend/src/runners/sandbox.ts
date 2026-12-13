import { Sandbox } from '@vercel/sandbox'
import type { ExecOptions, ExecResult, Role, Runner, Workspace } from './types.ts'

type NetworkPolicy = NonNullable<Parameters<typeof Sandbox.create>[0]>['networkPolicy']

export type SandboxRunnerOptions = {
  /**
   * The network the fix sandbox gets, for its agent: npm to install `droid`, and Factory's API with
   * the key added by the sandbox's proxy on the way out, so the key never enters the sandbox.
   * The review sandbox gets no network at all.
   */
  agentPolicy?: () => NetworkPolicy
  /** Environment for the fix sandbox's commands. Placeholders only: never a credential. */
  agentEnv?: Record<string, string>
}

/** Reads Sandbox credentials the way the SDK does, or from a personal token for local runs. */
function credentials() {
  const { VERCEL_TOKEN: token, VERCEL_TEAM_ID: teamId, VERCEL_PROJECT_ID: projectId } = process.env
  return token && teamId && projectId ? { token, teamId, projectId } : {}
}

/**
 * Runs each step in its own Vercel Sandbox: a fresh microVM, stopped when the step settles, or by
 * its timeout, which is the grant's own `maxSeconds`.
 */
export class SandboxRunner implements Runner {
  readonly name = 'vercel-sandbox'
  readonly options: SandboxRunnerOptions

  constructor(options: SandboxRunnerOptions = {}) {
    this.options = options
  }

  async open(role: Role, { handoffId, maxSeconds }: { handoffId: string; maxSeconds: number }): Promise<Workspace> {
    const networkPolicy: NetworkPolicy = role === 'fix' && this.options.agentPolicy ? this.options.agentPolicy() : 'deny-all'
    const sandbox = await Sandbox.create({
      ...credentials(),
      timeout: maxSeconds * 1000,
      resources: { vcpus: 2 },
      networkPolicy,
      tags: { app: 'relay', role, handoff: handoffId },
    })
    return new SandboxWorkspace(sandbox, role === 'fix' ? this.options.agentEnv ?? {} : {})
  }
}

class SandboxWorkspace implements Workspace {
  readonly sandbox: Sandbox
  readonly env: Record<string, string>
  stopped = false

  constructor(sandbox: Sandbox, env: Record<string, string>) {
    this.sandbox = sandbox
    this.env = env
  }

  get id() { return `sandbox:${this.sandbox.name}` }
  get root() { return `${this.sandbox.cwd}/relay` }

  async write(files: Record<string, string>) {
    await this.sandbox.writeFiles(
      Object.entries(files).map(([path, content]) => ({ path: `${this.root}/${path}`, content: Buffer.from(content) })),
    )
  }

  async read(path: string) {
    const buffer = await this.sandbox.readFileToBuffer({ path: `${this.root}/${path}` })
    return buffer ? buffer.toString('utf8') : null
  }

  async exec(cmd: string, args: string[], options: ExecOptions = {}): Promise<ExecResult> {
    const signal = options.timeoutMs
      ? AbortSignal.any([AbortSignal.timeout(options.timeoutMs), ...(options.signal ? [options.signal] : [])])
      : options.signal
    const done = await this.sandbox.runCommand({
      cmd,
      args,
      cwd: options.cwd ? `${this.root}/${options.cwd}` : this.root,
      env: { HOME: this.root, ...this.env, ...options.env },
      signal,
    })
    const [stdout, stderr] = await Promise.all([done.stdout(), done.stderr()])
    return { exitCode: done.exitCode ?? 1, stdout, stderr }
  }

  async stop() {
    if (this.stopped) return
    this.stopped = true
    await this.sandbox.stop()
  }
}

/**
 * The fix sandbox's network: npm for the `droid` CLI, and Factory's API with the key set by the
 * proxy. `FACTORY_API_KEY` inside the sandbox is a placeholder the proxy overwrites.
 */
export function factoryPolicy(apiKey: string, hosts = ['api.factory.ai', 'app.factory.ai']): NetworkPolicy {
  const keyed = [{ transform: [{ headers: { authorization: `Bearer ${apiKey}` } }] }]
  return { allow: { 'registry.npmjs.org': [], ...Object.fromEntries(hosts.map((host) => [host, keyed])) } }
}
