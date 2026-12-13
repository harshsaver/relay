import {attachCompanion} from '../relay.js'
import {hash} from '../receipts.js'

const find = selector => document.querySelector(selector)
const native = window.webkit?.messageHandlers?.relay
const post = (type,value='') => native?.postMessage({type,value})
const snippet = field => 'await client.send({ '+field+': "Hello" })'
const files = {
  'send.ts':'const client = new Messenger()\n\n'+snippet('message'),
  'failure.txt':'Messenger v2.4.0 · line 3 · Unknown field “message”. Expected “text”.',
  'send.test.ts':'assert.equal(captured.text, "Hello")'
}
const preview = {ticket:'T-17', sdk:'2.4.0', line:3, file:'send.ts', old:snippet('message'), patch:snippet('text')}
const docs = {
  preview,
  origin:['Harsh','Ran example',{ticket:'T-17',failed:true,sdk:preview.sdk,line:preview.line}],
  events:{
    packet:['Harsh','Prepared handoff',{ticket:'T-17',files,expected:'Capture Hello using the text field'}],
    receive:['Harsh','Sent T-17 to Nova',{packetHash:hash(files),recipient:'Rich',scope:'example only',expiresInSeconds:600}],
    results:['Nova','Checked example',{preview,previewHash:hash(preview),access:'expired'}]
  }
}
let screenNow,docsActive=false
const ui = attachCompanion({
  render({screen,task,dark,selectedDevice,button,icon,pair,row,card,field}) {
    screenNow=screen
    docsActive=!!task
    const atMap=['find','devices'].includes(screen)
    const top=find('.panel .top')
    const menu=button('scenes','<span aria-hidden="true">•••</span>','phone-menu','Demo controls')
    const device=find('.change-device')
    const context=device?.outerHTML ?? (screen==='receive'?'<div class="context">Rich’s Mac</div>':'')
    top.innerHTML=button('restart',icon('Radio',25)+'Relay','brand','Restart Relay')+
      '<div class="phone-tools">'+(atMap?button('docs',icon('FileText',17)+'Docs','open-docs','Docs That Run'):context)+menu+'</div>'
    if(task && atMap) {
      find('.map-caption p').textContent=screen==='find'?'Choose who can fix the example.':'Select a device to share send.ts.'
      find('.map-caption').insertAdjacentHTML('afterbegin','<div class="label">T-17 · Docs That Run</div>')
    }
    if (screen==='drop') {
      find('.ticket').removeAttribute('draggable')
      find('.hint').textContent='Drag the task onto Nova or tap to review.'
    }
    if (screen==='packet') {
      find('.hint').innerHTML='<div>One sandbox · 10 minutes · No secrets</div><div class="signed">'+icon('ShieldCheck',16)+'Signed with ML-DSA-65</div>'
    }
    if (screen==='track') find('.card p').textContent='Vercel Sandbox · sbx-17 · Simulation'
    if (screen==='approved') find('.card .label').textContent='T-17 · Local demo'
    if (task) {
      const main=find('.panel .main')
      if (screen==='drop') {
        find('.source b').textContent='Fix the docs example'
        find('.source p').textContent='send.ts · Line 3 · 1 failing check'
      } else if(screen==='packet') {
        find('.owner').textContent='Docs That Run · T-17'
        find('.card').outerHTML=card('Fix the docs example','','',row('FileCode2','send.ts','Line 3')+row('FileText','failure.txt','SDK v2.4.0')+row('CircleCheck','send.test.ts','Check'))
      } else if(screen==='receive') {
        find('.card h3').textContent='Fix the docs example'
        find('.card p').textContent='Nova can edit a copy of send.ts and rerun the check. Only Rich can publish.'
      } else if(screen==='track') {
        find('.card h3').textContent='Nova is checking line 3'
        find('[data-act="call"]').outerHTML=button('results','View result','go')
      } else if(screen==='results'||screen==='preview') {
        main.innerHTML=field(96,'Fix ready','Docs That Run · T-17')+card('send.ts · Line 3','Use the SDK’s text field','',row('Minus','message','Unknown field','negative')+row('Check','text','Recognized','positive'))+button('audit',icon('ShieldCheck',17)+'Signed activity','actionlink')
        find('.panel > .actions').outerHTML=pair('Activity','audit','Run fix in Docs','open-fix')
        main.querySelector('.actionlink').remove()
      } else if(screen==='approved') {
        find('.card p').textContent='You approved the example. Rich still controls publication.'
      }
    }
    find('#menus h3').textContent='Relay'
    find('#menus .list p').textContent='Offline demo · Simulated devices and calls. Choosing a screen starts a fresh handoff.'
    if(!find('#quick'))find('.choices').insertAdjacentHTML('beforebegin','<div id="quick">'+button('docs',icon('FileText',16)+'Docs That Run')+button('theme-mobile','','','Switch theme')+button('start-over',icon('RotateCcw',17),'','Restart demo')+'</div>')
    find('[data-act="theme-mobile"]').innerHTML=icon(dark?'Sun':'Moon',19)
  },
  handle(action,{screen,task,act,log}) {
    if(action==='docs'||action==='open-fix'){
      if(!find('#menus').hidden)act('close')
      if(action==='open-fix'&&screen==='results')act('preview')
      const fixed=action==='open-fix'
      if(native)post(fixed?'fixed':'docs')
      else openDocs(fixed)
      return true
    }
    if(action==='theme-mobile'||action==='start-over'){
      act('close')
      act(action==='theme-mobile'?'theme':'restart')
      if(action==='theme-mobile')post('theme',document.documentElement.dataset.appearance)
      return true
    }
    if(action==='download'&&native){
      post('share',JSON.stringify(log(),null,2))
      return true
    }
    if(action==='download'&&!native && navigator.share && navigator.canShare){
      const payload={files:[new File([JSON.stringify(log(),null,2)],'relay-events.json',{type:'application/json'})]}
      if(navigator.canShare(payload)){navigator.share(payload).catch(()=>{});return true}
    }
    post(['approved','track','results'].includes(action)?'success':'tap')
    return false
  }
})
window.relay=action=>{
  if(action==='handoff')ui.start(docs)
  if(action==='restart')ui.act('restart')
  if(action==='approve'&&screenNow==='preview'&&docsActive)ui.act('approved')
}

// Direct manipulation for touch screens without iOS's long-press drag session.
let drag
document.addEventListener('pointerdown',e=>{
  const ticket=e.target.closest('.ticket')
  if(ticket&&e.isPrimary){
    drag={ticket,x:e.clientX,y:e.clientY,target:find('[data-target] .orb')}
    ticket.setPointerCapture(e.pointerId)
  }
})
document.addEventListener('pointermove',e=>{
  if(!drag||!e.isPrimary)return
  const {ticket,x,y,target}=drag
  if(!drag.moved&&Math.hypot(e.clientX-x,e.clientY-y)<7)return
  drag.moved=true
  const rect=target.getBoundingClientRect()
  drag.over=Math.hypot(e.clientX-rect.x-rect.width/2,e.clientY-rect.y-rect.height/2)<rect.width*0.9
  ticket.style.translate=(e.clientX-x)+'px '+(e.clientY-y)+'px'
  ticket.style.zIndex=5
  target.closest('[data-target]').classList.toggle('dropover',drag.over)
})
function endDrag(e){
  if(!drag||!e.isPrimary)return
  const {moved,ticket,target,over}=drag
  drag=null
  ticket.style.cssText=''
  target.closest('[data-target]').classList.remove('dropover')
  if(!moved)return
  const ignore=ev=>{ev.stopImmediatePropagation();ev.preventDefault()}
  ticket.addEventListener('click',ignore,{capture:true,once:true})
  setTimeout(()=>ticket.removeEventListener('click',ignore,true),350)
  if(over&&e.type==='pointerup')ui.act('packet')
}
document.addEventListener('pointerup',endDrag)
document.addEventListener('pointercancel',endDrag)

// Shared standalone build for phones without a development provisioning profile.
function openDocs(fixed) {
  const modal=document.createElement('dialog')
  modal.className='docs'
  const field=fixed?'text':'message'
  modal.innerHTML='<header><button aria-label="Close">×</button><b>Docs That Run</b><button aria-label="Restart">↺</button></header>'+
    '<div class="label">Messaging · SDK v2.4.0 · T-17</div><h1>Send a message</h1><p>Check the example against a local SDK fixture.</p>'+
    '<div class="card"><header><b>send.ts</b><button class="run">▶ Run</button></header><pre>const client = new Messenger()\n\nawait client.send({ <strong>'+field+'</strong>: "Hello" })</pre></div>'+
    (fixed?'<div class="card"><b>Proposed fix · Line 3</b><p><del class="negative">message</del> → <b class="positive">text</b></p></div>':'')+
    '<div class="card" role="status">Ready to run</div>'
  document.body.append(modal)
  modal.showModal()
  const close=()=>{modal.close();modal.remove()}
  modal.querySelector('[aria-label="Close"]').onclick=close
  modal.querySelector('[aria-label="Restart"]').onclick=()=>{close();window.relay('restart');openDocs(false)}
  const run=()=>{
    const passed=modal.querySelector('strong').textContent==='text'
    const status=modal.querySelector('[role="status"]')
    status.innerHTML=passed?'<h3 class="positive">1 check passing</h3><p>Only Rich can publish this change.</p>':'<h3 class="negative">1 failing check</h3><p>Unknown field “message”. SDK v2.4.0 requires “text”.</p>'
    status.innerHTML+='<div class="actions"><button class="go">'+(passed?'Approve preview':'Hand Off')+'</button></div>'
    status.querySelector('button').onclick=()=>{close();window.relay(passed?'approve':'handoff')}
  }
  modal.querySelector('.run').onclick=run
  if(fixed)run()
}
