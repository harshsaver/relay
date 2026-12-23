// Drives dist/Relay-MuseCharm.html offline in light, dark and reduced motion: the full flow through the
// simulator controls, the decline and stop branches, and a clean console. Needs RELAY_CHROME (see README).
import { chromium } from 'playwright-core'
import { pathToFileURL, fileURLToPath } from 'node:url'
import { dirname, resolve } from 'node:path'
import assert from 'node:assert/strict'

const prototype = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const url = pathToFileURL(resolve(prototype, 'dist/Relay-MuseCharm.html')).href
const browser = await chromium.launch({ executablePath: process.env.RELAY_CHROME, headless: true })

async function until(screen, scene, ms = 10000) {
  const end = Date.now() + ms
  while (Date.now() < end) {
    if (await screen.evaluate(() => window.charm.scene) === scene) return new Promise(r => setTimeout(r, 450)) // scenes fade in over 0.35 s
    await new Promise(r => setTimeout(r, 100))
  }
  assert.fail(`never reached ${scene}`)
}
const visible = (screen, text) => screen.evaluate(t => [...document.querySelectorAll('.scene.on *')]
  .some(el => el.textContent.trim() === t && el.checkVisibility({ opacityProperty: true })), text)

for (const [theme, reducedMotion] of [['light', 'no-preference'], ['dark', 'no-preference'], ['dark', 'reduce']]) {
  const page = await browser.newPage({ viewport: { width: 1100, height: 820 }, colorScheme: theme, reducedMotion, offline: true })
  const errors = []
  page.on('pageerror', e => errors.push(String(e)))
  page.on('console', m => { if (m.type() === 'error') errors.push(m.text()) })
  await page.goto(`${url}?auto=0&theme=${theme}`)
  await page.waitForTimeout(600) // the first scene fades in over 0.35 s
  const screen = page.frames().find(f => f !== page.mainFrame())
  const label = `${theme}/${reducedMotion}`

  assert.deepEqual(await screen.evaluate(() => [innerWidth, innerHeight, document.documentElement.dataset.theme]), [480, 480, theme], label)
  assert.equal(await screen.evaluate(() => window.charm.scene), 'idle', label)
  assert.ok(await visible(screen, 'Rich’s Muse'), label)

  await page.click('#tap')
  await until(screen, 'incoming')
  await page.waitForTimeout(reducedMotion === 'reduce' ? 100 : 1600)
  for (const t of ['Harsh sent you a task', 'Fix the docs example', 'T-17 · send.ts', 'Not now']) assert.ok(await visible(screen, t), `${label}: ${t}`)
  if (reducedMotion === 'reduce') assert.equal(await screen.evaluate(() => getComputedStyle(document.getElementById('impact')).display), 'none', label)

  await page.click('[data-cmd="accept"]')
  await page.waitForTimeout(100)
  assert.equal(await screen.evaluate(() => window.charm.act('decline')), false, `${label}: Not now after Accept`)
  await until(screen, 'working')
  assert.ok(await visible(screen, 'Rich accepted · Access on'), label)
  await until(screen, 'done')
  assert.ok(await visible(screen, 'Fix ready'), label)
  assert.equal(await page.textContent('#status'), 'Rich’s Muse · Fix ready · the preview goes to Harsh', label)

  await page.click('[data-cmd="reset"]'); await page.click('#tap'); await page.waitForTimeout(300)
  await page.click('[data-cmd="decline"]')
  await until(screen, 'off')
  assert.equal(await screen.textContent('#who'), 'Rich declined', label)

  await page.click('[data-show="working"]'); await until(screen, 'working')
  await page.click('[data-cmd="stop"]'); await until(screen, 'off')
  assert.equal(await screen.textContent('#who'), 'Harsh revoked access', label)
  assert.equal(await page.getAttribute('[data-show="stopped"]', 'aria-current'), 'step', label)

  assert.deepEqual(errors, [], label)
  await page.close()
  console.log(`ok ${label}`)
}
// Opened with a double click: auto-play runs the whole loop with no clicks, and the theme reaches the screen.
{
  const page = await browser.newPage({ viewport: { width: 1100, height: 820 }, colorScheme: 'light', offline: true })
  const errors = []
  page.on('pageerror', e => errors.push(String(e)))
  await page.goto(url)
  const screen = page.frames().find(f => f !== page.mainFrame())
  const seen = [], end = Date.now() + 40000
  while (seen.length < 5 && Date.now() < end) {
    const s = await screen.evaluate(() => window.charm.scene)
    if (seen.at(-1) !== s) seen.push(s)
    await new Promise(r => setTimeout(r, 150))
  }
  assert.deepEqual(seen, ['idle', 'incoming', 'working', 'done', 'idle'], 'auto-play')
  assert.equal(await screen.evaluate(() => document.documentElement.dataset.theme), 'light', 'auto-play theme')
  assert.deepEqual(errors, [], 'auto-play')
  await page.close()
  console.log('ok auto-play')
}

// Touches inside the screen, keys (forwarded by the screen once it has focus), ?size=480 and ?bare=1.
{
  const page = await browser.newPage({ viewport: { width: 1100, height: 820 }, offline: true })
  const errors = []
  page.on('pageerror', e => errors.push(String(e)))
  await page.goto(`${url}?auto=0&theme=dark`)
  await page.waitForTimeout(600)
  const screen = page.frames().find(f => f !== page.mainFrame())
  const box = await page.locator('#charm').boundingBox()
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2)
  await until(screen, 'incoming'); await page.waitForTimeout(1200)
  await screen.click('#accept'); await until(screen, 'working')
  await page.keyboard.press('s'); await until(screen, 'off')
  assert.equal(await screen.textContent('#who'), 'Harsh revoked access', 'keys')
  await page.keyboard.press('r'); await until(screen, 'idle')
  await page.keyboard.press('t'); await until(screen, 'incoming'); await page.waitForTimeout(900)
  await page.keyboard.press('n'); await until(screen, 'off')
  assert.equal(await screen.textContent('#who'), 'Rich declined', 'keys')
  await page.goto(`${url}?auto=0&size=480&bare=1`)
  assert.deepEqual(await page.evaluate(() => {
    const r = document.querySelector('.screen').getBoundingClientRect()
    return [Math.round(r.width), Math.round(r.height), getComputedStyle(document.querySelector('.panel')).display]
  }), [480, 480, 'none'], 'size=480 bare=1')
  assert.deepEqual(errors, [], 'touches')
  await page.close()
  console.log('ok touches, keys, size and bare')
}

await browser.close()
console.log('Muse Charm simulator: all checks passed')
