// Builds the Muse Charm files from charm/space.html, charm/simulator.html and Art/stick-figures. No dependencies.
//   dist/Relay-MuseCharm-Screen.html  the 480 × 480 charm screen (a page a real Muse Charm can open)
//   dist/Relay-MuseCharm.html         the simulator, with that screen embedded as srcdoc
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const prototype = resolve(here, '..')
const art = resolve(prototype, '../Art/stick-figures')
const ART = ['agent-rich', 'harsh-wave', 'harsh-wave-dark']

function symbol(name) {
  const svg = readFileSync(join(art, `${name}.svg`), 'utf8')
  const m = svg.match(/<svg\b([^>]*)>([\s\S]*)<\/svg>/)
  const box = m && m[1].match(/viewBox="([^"]+)"/)
  if (!box) throw new Error(`${name}.svg has no <svg viewBox>`)
  return `<symbol id="art-${name}" viewBox="${box[1]}">${m[2].trim().replace(/>\s+</g, '><')}</symbol>`
}
const attr = s => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
const fill = (file, marker, value) => {
  const text = readFileSync(join(here, file), 'utf8')
  if (!text.includes(marker)) throw new Error(`${file} has no ${marker}`)
  return text.replace(marker, () => value)
}

const screen = fill('space.html', '{{symbols}}', ART.map(symbol).join(''))
const simulator = fill('simulator.html', '{{space}}', attr(screen))
mkdirSync(join(prototype, 'dist'), { recursive: true })
writeFileSync(join(prototype, 'dist/Relay-MuseCharm-Screen.html'), screen)
writeFileSync(join(prototype, 'dist/Relay-MuseCharm.html'), simulator)
console.log(`Muse Charm: Relay-MuseCharm.html ${Math.round(simulator.length / 1024)} KB, Relay-MuseCharm-Screen.html ${Math.round(screen.length / 1024)} KB`)
