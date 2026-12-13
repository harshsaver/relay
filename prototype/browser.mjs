import {chromium} from 'playwright-core'
import {pathToFileURL} from 'node:url'
import {resolve} from 'node:path'
export async function launch(){
 const browser=await chromium.launch({executablePath:process.env.RELAY_CHROME,headless:true})
 const page=await browser.newPage({viewport:{width:1100,height:820},reducedMotion:'reduce',offline:true})
 page.on('pageerror',err=>console.error(err))
 await page.goto(pathToFileURL(resolve('dist/Relay-Prototype.html')).href+'?inspect=1')
 return {page,browser}
}
