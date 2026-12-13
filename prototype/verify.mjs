import {launch} from './browser.mjs'
import {strict as assert} from 'node:assert'
import {verify as check,generateKeyPairSync,createPublicKey} from 'node:crypto'
import {verify,hash} from './receipts.js'
import {join} from 'node:path'
import {readFile} from 'node:fs/promises'
const {page,browser}=await launch()
const act=async key=>page.locator('button[data-act="'+key+'"]').first().click({timeout:2600})
const go=async key=>page.evaluate(k=>window.relayTest.jump(k),key)
const state=()=>page.locator('body').getAttribute('data-scene')
const same=async key=>assert.equal(await state(),key)
const snap=async name=>{if(process.env.RELAY_OUT)await page.screenshot({path:join(process.env.RELAY_OUT,name+'.png')})}
async function findDevices(layout){
 await same('find')
 assert.equal(await page.locator('.device-pin').count(),0)
 await snap(layout+'-empty')
 await act('devices')
 await same('devices')
 assert.equal(await page.locator('.device-pin').count(),3)
 await snap(layout+'-pins')
 await act('theme')
 await snap(layout+'-pins-dark')
 await act('theme')
 await act('find')
 await same('find')
 await act('devices')
 const entries=[['muse','Harsh’s Muse'],['x','X’s Mac'],['rich','Rich’s Mac']]
 for(const [key,label] of entries){
  await act('select-'+key)
  await same('nearby')
  assert.equal(await page.locator('.change-device').innerText(),label)
  assert.match(await page.locator('.title').textContent(),/Nova/)
  if(key!=='rich'){await act('browse');await same('devices')}
 }
 const events=await page.evaluate(()=>window.relayTest.snapshot().events.map(e=>e.data))
 assert.deepEqual(events.filter(e=>e.action==='Selected device').map(e=>e.details.device),entries.map(e=>e[1]))
 assert.equal(events.filter(e=>e.action==='Shared Nova’s contact').length,1)
}
try{
 const keys=await page.evaluate(()=>Object.keys(window.relayTest.scenes))
 assert.equal(keys.length,20);await findDevices('mac');await snap('desktop')
 await act('intro');await act('identity');await act('idback');await act('drop')
 await page.dragAndDrop('.ticket','[data-target]',{timeout:3000})
 await same('packet');await act('receive');await act('track');await act('square')
 await same('track');await act('theme');await snap('mini')
 await act('call');await act('talk');await act('alert');await act('results')
 await act('preview');await act('minus');await act('plus');await act('plus')
 assert.ok(await page.locator('.guard.negative').count())
 await snap('blocked')
 await act('mac');await act('approved');await act('audit')
 await snap('audit')
 assert.match(await page.locator('.title').textContent(),/valid/)
 await act('tamper');assert.match(await page.locator('.title').textContent(),/detected/)
 await act('auditback')
 const download=page.waitForEvent('download',{timeout:3500})
 await act('download')
 const log=JSON.parse(await readFile(await (await download).path(),'utf8'))
 assert.ok(verify(log));assert.equal(log.events.at(-1).data.action,'Approved preview')
 const prefix=generateKeyPairSync('ml-dsa-65').publicKey.export({format:'der',type:'spki'}).subarray(0,-1952)
 for(const item of log.events){
  const pub=createPublicKey({key:Buffer.concat([prefix,Buffer.from(log.keys[item.data.by],'base64')]),format:'der',type:'spki'})
  assert.ok(check(null,Buffer.from(JSON.stringify(item.data)),pub,Buffer.from(item.signature,'base64')))
 }
 console.log('Verified',log.length,'exported signatures independently via Node')
 const bad=structuredClone(log);bad.events[1].data.action='Deploy now';assert.equal(verify(bad),false)
 const src=structuredClone(log)
 const packet=src.events.find(e=>e.data.action==='Prepared handoff')
 packet.data.details.files['brief.md']='Changed during transfer'
 assert.equal(verify(src),false)
 const preview=log.events.find(e=>e.data.action==='Checked the patch').data.details.preview
 assert.equal(preview.placement,'alert')
 assert.equal(log.events.at(-1).data.details.previewHash,hash(preview))
 const reordered=structuredClone(log);reordered.events.reverse();assert.equal(verify(reordered),false)
 await act('return');await same('approved')
 await act('restart');await same('find');await act('scenes');await act('scene-receive');await act('declined')
 await act('retry');await act('packet');await act('receive');await act('track')
 await act('call');await act('skip');await same('results');await go('track');await act('revoke');await act('stopped');await act('audit')
 assert.match(await page.locator('.title').textContent(),/valid/)
 await go('offline');await act('reconnect');await same('track')
 await act('theme')
 await page.goto(new URL('Relay-ESP32.html?inspect=1',page.url()).href)
 await findDevices('esp');assert.equal(await page.locator('.case').count(),1)
 await act('intro');await act('drop');await act('packet');await act('receive');await act('track');await act('call');await act('talk');await act('inline');await act('results')
 await act('preview');await act('plus');await act('approved');await act('audit')
 assert.match(await page.locator('.title').textContent(),/valid/)
 const report=[]
 for(const [w,h,mini] of [[1000,800,false],[390,820,true],[340,680,false],[340,680,true]]){
  await page.setViewportSize({width:w,height:h})
  await act(mini?'square':'mac')
  for(const k of keys){
   await go(k)
   if(k==='preview')await act('plus')
   const layout=await page.evaluate(()=>{
    const rect=el=>el.getBoundingClientRect(),panel=document.querySelector('.panel'),main=document.querySelector('.main')
    const bounds=rect(panel),upper=rect(main.firstElementChild).top-rect(main.previousElementSibling).bottom,lower=rect(main.nextElementSibling).top-rect(main.lastElementChild).bottom
    const clipped=Array.from(panel.querySelectorAll('button,.row,.card,.field,.hint,.source')).filter(el=>rect(el).left<bounds.left-1||rect(el).right>bounds.right+1||el.scrollWidth>el.offsetWidth+2).map(el=>[el.className,el.innerText,el.scrollWidth-el.offsetWidth])
    return {upper:Math.round(upper),lower:Math.round(lower),clipped,extra:document.body.scrollWidth-innerWidth}
   })
   if(layout.upper<-1||layout.lower<-1||layout.clipped.length||layout.extra)report.push({k,w,mini,...layout})
  }
 }
 console.log(keys.length+' screens × 4 layouts. Layout issues:',JSON.stringify(report));assert.equal(report.length,0)
 await page.emulateMedia({reducedMotion:'no-preference'})
 await act('restart')
 await act('devices')
 const animations=await page.locator('.device-pin').evaluateAll(pins=>pins.map(pin=>{
  const style=getComputedStyle(pin)
  return [style.animationName,parseFloat(style.animationDelay)]
 }))
 assert.deepEqual(animations,[['surface',.09],['surface',.27],['surface',.46]])
 await page.locator('.device-pin').evaluateAll(pins=>Promise.all(pins.flatMap(pin=>pin.getAnimations().map(anim=>anim.finished))))
 await act('select-muse');await same('nearby')
 console.log('Verified staggered device pins and selection with motion enabled')
}finally{await browser.close()}
