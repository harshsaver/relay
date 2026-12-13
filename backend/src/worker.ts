/**
 * One worker role in its own process: `node src/worker.ts fix|review|approve`. It shares the store
 * with the API server and coordinates with the other workers only through Board claims.
 * Run the server with RELAY_WORKERS= (empty) when the workers run on their own.
 */
import { createApp, configFromEnv } from './app.ts'
import type { StepKey } from './store.ts'
import { consoleLog } from './util.ts'

const role = process.argv[2] as StepKey
if (!['fix', 'review', 'approve'].includes(role)) {
  console.error('usage: node src/worker.ts fix|review|approve')
  process.exit(2)
}
const config = configFromEnv()
if (config.board !== 'vercel') {
  console.error('A separate worker process needs a shared board: RELAY_BOARD=vercel, with BOARD_URL for `vb serve`.')
  process.exit(2)
}
const app = await createApp(config)
consoleLog('worker.started', { role, board: app.crew.where })
app.workers.start([role])
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => { app.close(); process.exit(0) })
