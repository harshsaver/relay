import { createServer } from 'node:http'
import { createApp, configFromEnv } from './app.ts'
import { consoleLog } from './util.ts'

const config = configFromEnv()
const app = await createApp(config)
const port = Number(process.env.PORT ?? 8787)
const host = process.env.HOST ?? '127.0.0.1'

const server = createServer(async (req, res) => {
  try {
    const chunks: Buffer[] = []
    let size = 0
    for await (const chunk of req) {
      size += chunk.length
      if (size > 256 * 1024) { res.writeHead(413).end(); return }
      chunks.push(chunk)
    }
    const headers = new Headers()
    for (const [name, value] of Object.entries(req.headers)) if (typeof value === 'string') headers.set(name, value)
    const request = new Request(`http://${host}:${port}${req.url ?? '/'}`, {
      method: req.method,
      headers,
      body: req.method === 'GET' || req.method === 'HEAD' ? undefined : Buffer.concat(chunks),
    })
    const response = await app.handle(request)
    res.writeHead(response.status, Object.fromEntries(response.headers))
    res.end(Buffer.from(await response.arrayBuffer()))
  } catch (error) {
    consoleLog('server.error', { message: String(error) })
    if (!res.headersSent) res.writeHead(500)
    res.end()
  }
})

server.listen(port, host, () => {
  consoleLog('relay.listening', { url: `http://${host}:${port}`, board: app.crew.where, channel: config.channel, runner: config.runner, agent: config.agent, workers: config.workers })
})

app.workers.start(config.workers)
const sweeper = setInterval(() => { app.service.sweep().catch((error) => consoleLog('sweep.error', { message: String(error) })) }, 1_000)
await app.service.sweep()

for (const signal of ['SIGINT', 'SIGTERM'] as const) {
  process.on(signal, () => {
    clearInterval(sweeper)
    server.close()
    app.close()
    process.exit(0)
  })
}
