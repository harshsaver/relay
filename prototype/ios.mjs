import {build} from 'esbuild'
import {readFileSync, writeFileSync, mkdirSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {chromium} from 'playwright-core'

process.chdir(fileURLToPath(new URL('.', import.meta.url)))
const read = path => readFileSync(path, 'utf8')
const out = '../Relay/'
if (process.argv.includes('--icon')) {
  const browser = await chromium.launch({headless:true,executablePath:process.env.RELAY_CHROME})
  try {
    const page = await browser.newPage({viewport:{width:256,height:256},deviceScaleFactor:4})
    await page.setContent('<style>'+read('relay.css')+'body{height:100vh;display:grid;place-items:center;background:radial-gradient(ellipse at 88% 20%,#95e8ff,transparent 65%),radial-gradient(ellipse at 0% 100%,#b4a4ff,transparent 74%),#e7edff}.orb{--size:144px}.rings{--size:143px;mask-image:none;border-color:#ffffffba;border-width:1.5px}</style><div class="rings"></div><div class="rings r2"></div><div class="orb"><span></span></div>')
    await page.screenshot({path:out+'Assets.xcassets/AppIcon.appiconset/Relay.png'})
  } finally { await browser.close() }
} else {
  mkdirSync('dist', {recursive:true})
  const result = await build({absWorkingDir:process.cwd(),entryPoints:['mobile/phone.js'],write:false,bundle:true,format:'iife',platform:'browser',target:'safari17',minify:true,legalComments:'none'})
  const licenses = ['lucide','@noble/post-quantum','@noble/hashes'].map(name=>name+'\n'+read('node_modules/'+name+'/LICENSE')).join('\n')
  writeFileSync('dist/RelayPhone.html', '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; script-src \'unsafe-inline\'"><meta name="apple-mobile-web-app-capable" content="yes"><meta name="apple-mobile-web-app-title" content="Relay"><title>Relay</title><style>'+read('relay.css')+'\n'+read('mobile/phone.css')+'</style></head><body data-ios><div id="app"></div><script>'+result.outputFiles[0].text.replace(/<\/script/gi,'<\\/script')+'</script><!--'+licenses.replaceAll('--','—')+'--></body></html>')
}
