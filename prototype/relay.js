import {Radio,Laptop,History,Sun,Moon,Square,ChevronLeft,ChevronRight,ChevronDown,X,Check,ShieldCheck,Lock,FileText,ClipboardList,FileCode2,GripVertical,BadgeCheck,Phone,PhoneOff,ArrowDownToLine,Users,Plus,Minus,CheckCheck,WifiOff,KeyRound,MessageCircle,Wifi,RotateCcw,Grid2x2,CircleCheck,ShieldX,Timer} from 'lucide'
import {nearbyDevices,discovery} from './discovery.js'
import {newDemo,verify,hash} from './receipts.js'
const icons={Radio,Laptop,History,Sun,Moon,Square,ChevronLeft,ChevronRight,ChevronDown,X,Check,ShieldCheck,Lock,FileText,ClipboardList,FileCode2,GripVertical,BadgeCheck,Phone,PhoneOff,ArrowDownToLine,Users,Plus,Minus,CheckCheck,WifiOff,KeyRound,MessageCircle,Wifi,RotateCcw,Grid2x2,CircleCheck,ShieldX,Timer}
const icon=(key,w=16)=>'<svg aria-hidden="true" width="'+w+'" height="'+w+'" viewBox="0 0 24 24" stroke="currentColor" fill="none" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">'+icons[key].map(([tag,props])=>'<'+tag+' '+Object.entries(props).filter(([k])=>k!=='key').map(([k,v])=>k+'="'+v+'"').join(' ')+'/>').join('')+'</svg>'
const scenes={
 find:'Find My',devices:'Nearby devices',nearby:'Discover',intro:'NameDrop',id:'Agent ID',drop:'AirDrop',packet:'Review handoff',receive:'Incoming task',track:'Find My Agent',call:'Incoming call',talk:'FaceTime for agents',results:'Test results',preview:'Try the fix',approved:'Owner approval',audit:'Signed activity',tamper:'Integrity check',revoke:'Revoke access',stopped:'Stopped',declined:'Declined',offline:'Device offline'
}
const keys=Object.keys(scenes)
const q=k=>document.getElementById(k)
let companion, task
export function attachCompanion(controller) {
 companion=controller
 dark=matchMedia('(prefers-color-scheme: dark)').matches
 render()
 return {act, start:scenario=>jump('devices',scenario), snapshot:()=>demo.exportLog()}
}
let compact=false,dark=false,screen='find',selectedDevice=null,choice='inline',count=4,blocked=false,returnTo='approved',idBack='intro',demo=newDemo()
// Synthetic sources travel inside the signature. No access to the host filesystem.
const packetFiles={
 'team-limit.test.ts':'import {canJoin} from "./signup"\nimport {strict as assert} from "node:assert"\nassert.equal(canJoin(3),true)\nassert.equal(canJoin(4),false)\n',
 'signup.patch':'--- a/signup.ts\n+++ b/signup.ts\n@@ -1 +1,2 @@\n-export const canJoin = (members: number) => true\n+const LIMIT = 4\n+export const canJoin = (members: number) => members <= LIMIT\n',
 'brief.md':'The form accepts a fifth teammate. Keep the fourth spot available, block the fifth and explain the limit.'
}
const canJoin=n=>n<4
const previewArtifact=()=>task?.preview??({ticket:'T-17',placement:choice,limit:4,warning:'This team already has four members.',patch:'export const canJoin = (members: number) => members < LIMIT'})
const eventInfo={
 devices:['Relay','Found nearby devices',{devices:Object.values(nearbyDevices).map(d=>d.label)}],
 drop:['Harsh','Added Nova',{access:'none'}],
 packet:['Harsh','Prepared handoff',{ticket:'T-17',files:packetFiles,expected:'accept 4 and block 5'}],
 receive:['Harsh','Sent T-17 to Nova',{recipient:'Rich',packetHash:hash(packetFiles),expiresInSeconds:600,scope:'one sandbox, no deployment'}],
 track:['Rich','Accepted T-17',{agent:'Nova',sandbox:'sbx-17',production:false}],
 call:['Nova','Requested a decision',{question:'Where should the team limit appear?'}],
 talk:['Harsh','Answered Nova’s call',{}],

 declined:['Rich','Declined T-17',{access:'none'}],
 stopped:['Harsh','Revoked access',{task:'T-17',active:false}],
 offline:['Relay','Lost device signal',{last:'testing',current:'unknown'}]
}
function signResult(){
 const preview=previewArtifact()
 demo.append('Nova','Checked the patch',{preview,previewHash:hash(preview),fourthAccepted:canJoin(3),fifthBlocked:!canJoin(4),access:'expired'})
}
function logStep(k){
 if(task?.events[k]){demo.append(...task.events[k]);return}
 if(k==='results'){demo.append('Harsh','Chose error placement',{style:choice});signResult()}
 if(k==='preview')demo.append('Harsh','Opened preview',{task:'T-17',previewHash:hash(previewArtifact())})
 if(k==='approved')demo.append('Harsh','Approved preview',{task:'T-17',previewHash:hash(previewArtifact()),publish:false})
 if(eventInfo[k])demo.append(...eventInfo[k])
}
function selectDevice(id){
 const d=nearbyDevices[id]
 if(!d)return
 demo.append('Harsh','Selected device',{device:d.label,access:'none'})
 if(!selectedDevice)demo.append('Rich','Shared Nova’s contact',{agent:'Nova',keyFingerprint:demo.fingerprint.replace(' ',''),access:'none'})
 selectedDevice=d
}
function jump(dest,scenario){
 task=scenario
 if(!keys.includes(dest))dest='find'
 demo=newDemo();selectedDevice=null;choice='inline';blocked=false;count=4;idBack='intro';returnTo='approved'
 if(task)demo.append(...task.origin)
 if(dest!=='find')logStep('devices')
 if(!['find','devices'].includes(dest))selectDevice('rich')
 const order=['drop','packet','receive','track','call','talk','results','preview','approved']
 const last={nearby:0,intro:0,id:0,declined:3,revoke:4,stopped:4,offline:4,audit:9,tamper:9}[dest]??order.indexOf(dest)+1
 for (let k of order.slice(0,last))logStep(k)
 if(['stopped','declined','offline'].includes(dest))logStep(dest)
 screen=dest
 render()
}
const button=(a,s,cls='',label='')=>'<button type="button" data-act="'+a+'" class="'+cls+'"'+(label?' aria-label="'+label+'"':'')+'>'+s+'</button>'
const orb=(n,c='')=>'<div aria-hidden="true" class="orb '+c+'" style="--size:'+n+'px"><span></span></div>'
const rings='<div class="rings"></div><div class="rings r2"></div><div class="rings r3"></div>'
const title=(s,yes=false)=>'<div class="title">'+s+(yes?icon('BadgeCheck',20):'')+'</div>'
const field=(n,s='Nova',sub='Rich Lira’s agent · Factory Droid',more='',muted=false)=>'<div class="field"><div class="waves" style="--size:'+n+'px">'+rings+orb(n,muted?'gray':'')+more+'</div>'+title(s,s==='Nova')+(sub?'<div class="owner">'+sub+'</div>':'')+'</div>'
const card=(label,head,sub='',extra='',classes='')=>'<div class="card '+classes+'">'+(label?'<div class="label">'+label+'</div>':'')+(head?'<h3>'+head+'</h3>':'')+(sub?'<p>'+sub+'</p>':'')+extra+'</div>'
const row=(ic,t,b,c='')=>'<div class="row">'+(ic?icon(ic):'')+'<b>'+t+'</b><span class="'+c+'">'+b+'</span></div>'
const pair=(l,a,r,b,cls='',right='')=>'<div class="actions">'+button(a,l,cls)+button(b,r,'go '+right)+'</div>'
const head=(s,info)=>'<div class="field">'+title(s)+'<div class="owner">'+info+'</div></div>'
function panelContent(k,mini){
 const use=(long,short)=>mini?short:long
 const nova=n=>field(n,'Nova',use('Rich Lira’s agent · Factory Droid','Rich Lira · Factory Droid'))
 const file=(n,label)=>row('FileCode2',n,label,'muted')
 let main='',actions='',person=k==='receive'?'Rich':'Harsh'
 const id=demo.fingerprint
 const home='<div class="context">'+icon(mini?(k==='offline'?'WifiOff':'Wifi'):'Laptop')+person+'’s '+(mini?'Relay':'Mac')+'</div>'
 const change=selectedDevice&&k==='nearby'?button('browse',icon(selectedDevice.kind)+selectedDevice.label+icon('ChevronDown',13),'context change-device','Change device, currently '+selectedDevice.label):home
 const top='<div class="top"><div class="brand">'+icon('Radio',21)+'Relay</div>'+change+'</div>'
 if(k==='find'||k==='devices'){
  const {map,area,footer}=discovery(k==='devices',mini,button,icon)
  return map+top+area+footer
 }
 if(k==='nearby'){
   const satellites=button('intro','','orbHit','Meet Nova')+'<div class="sat">'+orb(use(44,28),'mint')+'Atlas</div><div class="sat">'+orb(use(44,28),'sun')+'Mira</div>'
   main=field(use(113,51),'Nova','Rich Lira · Factory Droid',satellites)+card('Nearby agents','Rich is sharing Nova',use('Exchange contact cards to send task requests. Access stays off until Rich accepts.','No project access yet.'),'','center')
   actions=pair('View ID','identity','Meet Nova','intro')
 }else if(k==='intro'){
   main=nova(use(119,46))+card('Contact request',use('Rich shared Nova with you','Rich shared Nova'),use('Adding Nova lets you request help. Rich approves each task.','Rich approves each task.'))
   actions=pair('View ID','identity','Add Nova','drop')
 }else if(k==='id'){
   main=use(nova(91),head('Nova','Rich Lira · Factory Droid'))+card('Agent identity','','',row('KeyRound','Key ID',id,'mono')+row('ShieldCheck','Owner','Rich Lira')+row('Lock','Project access','None'))
   actions=pair('Back','idback',idBack==='drop'?'Review task':'Add Nova',idBack==='drop'?'packet':'drop')
 }else if(k==='drop'){
   main='<div data-target="nova">'+nova(use(104,47))+'</div>'+button('packet','<div class="source"><div class="tileicon">'+icon('ClipboardList',22)+'</div><div><b>Fix team sign-up</b><p>Board T-17 · 1 failing test</p></div>'+icon('GripVertical')+'</div>','ticket','Review task for Nova').replace('<button','<button draggable="true"')+'<div class="hint">'+use('Drop the task on Nova or tap to review.','Tap the task to review.')+'</div>'
   actions=pair('View ID','identity','Review task','packet')
 }else if(k==='packet'){
   main=use(field(70,'Send to Nova?','Vercel Board · T-17'),head('Send to Nova?','Vercel Board · T-17'))+card('Fix team sign-up','','',file('team-limit.test.ts','Test')+file('signup.patch','Changes')+row('FileText','brief.md','Next step','muted'))+'<div class="hint">'+use('One sandbox · 10 minutes · No secrets or chat history','10 min · No secrets or chat')+'</div>'
   actions=pair('Back','dropback','Send to Nova','receive')
 }else if(k==='receive'){
   main=field(use(104,43),'Accept task?','Harsh → Nova · T-17')+card('From Harsh','Fix team sign-up',use('Allow Nova to edit a copy, run tests and return one preview. Only Harsh can ship.','One patch. No production access.'),use(row('Timer','Access expires','10 minutes'),''))
   actions=pair('Decline','declined','Accept & run','track','negative')
 }else if(k==='track'){
   main='<div class="trail"><div class="nodes"><div class="station">'+icon('Laptop',22)+'<span>Harsh</span></div><div class="station">'+icon('CheckCheck',21)+'<span>Rich</span></div><div class="station end">'+rings+orb(use(71,41))+'<span>Sandbox</span></div></div></div>'+card('Find My Agent · T-17','Nova is testing the fix',use('Vercel Sandbox · sbx-17','Sandbox sbx-17 · Active'),use(row('CircleCheck','Rich accepted','Access on','positive')+row('Lock','Production access','Off'),'')) +button('audit',icon('ShieldCheck')+'Signed activity','actionlink')
   actions=pair('Revoke','revoke','Take a call','call','negative')
 }else if(k==='call'){
   main=field(use(139,40),'Nova','Incoming call · Rich’s agent')+card('FaceTime for agents','One quick decision',use('Where should people see the team limit?','Where should the limit appear?'),'','center')
   actions='<div class="calls">'+button('skip','<span>'+icon('PhoneOff',23)+'</span>Use default')+button('talk','<span>'+icon('Phone',23)+'</span>Answer','answer')+'</div>'
 }else if(k==='talk'){
   const p=(v,t,i)=>button(v,icon(i,17)+t+(choice===v?icon('CircleCheck',17):''),'pick'+(choice===v?' selected':''))
   const wave='<div class="waveform" aria-hidden="true">'+[3,7,11,5,9,15,20,12,6,9,14,24,32,18,12,21,15,8,14,9,5,11,7,4].map(n=>'<i style="--h:'+n*3+'%"></i>').join('')+'</div>'
   main=use(field(67,'Nova','Connected · Audio simulation'),head('Nova','Audio simulation'))+wave+card('Where should the limit appear?',use('“This team already has four members.”','Team full'))+'<div class="box">'+p('inline','Below the roster','Users')+p('alert','In a banner','MessageCircle')+'</div>'
   actions=pair('Use default','skip','Send choice','results','negative')
 }else if(k==='results'){
   main=field(use(81,32),'Checks passed','Nova · Access ended')+card('Preview ready · T-17','','',row('CircleCheck','4 people','Accepted','positive')+row('CircleCheck','5th person','Blocked','positive')+use(row('MessageCircle','Message',choice==='inline'?'Below roster':'Banner'),''))+use('<div class="hint">The preview is ready for Harsh.</div>','')
   actions=pair('Activity','audit','Try preview','preview')
 }else if(k==='preview'){
   const msg=blocked?'<div class="guard negative" role="status">'+previewArtifact().warning+'</div>':''
   main=use(head('Team sign-up','Preview · T-17'),'')+card('Preview · Team sign-up','','',(choice==='alert'?msg:'')+'<div class="tally">'+['H','R','J','A'].map((s,i)=>'<span class="member '+(i<count?'':'empty')+'">'+(i<count?s:'')+'</span>').join('')+'</div><div class="guard">'+count+' of 4 members</div>'+(choice==='inline'?msg:'')+'<div class="actions">'+button('minus',icon('Minus')+' Remove','remove').replace('<button',count===0?'<button disabled':'<button')+button('plus',icon('Plus')+' Add','go')+'</div>')+'<p class="hint">'+use('Try adding a fifth person. Only the owner can approve the preview.','Try adding a fifth person.')+'</p>'
   actions=pair('Back','resultback','Approve','approved')
 }else if(k==='approved'){
   main=field(use(107,48),'Approved','By Harsh · T-17')+card('Board updated','Preview approved',use('The checks and approval are on the task. Production is unchanged.','No production deploy.'),'','center')
   actions=pair('Activity','audit','Done','restart')
 }else if(k==='audit'||k==='tamper'){
   const log=demo.exportLog(),sample=structuredClone(log)
   if(k==='tamper')sample.events.at(-1).data.action='Ship to production'
   const ok=verify(sample)
   const tail=sample.events.slice(mini?-1:-3).map(e=>row(ok?'ShieldCheck':'ShieldX',e.data.action,e.data.by,ok?'positive':'negative')).join('')
   main=use(field(54,ok?'Signatures valid':'Change detected','ML-DSA-65 · Demo keys'),head(ok?'Signatures valid':'Change detected','ML-DSA-65 · Demo keys'))+card(ok?log.length+' signed events':'Altered copy · Rejected','','',tail+'<p class="mono">'+use('Root · ','')+log.root.slice(0,14)+'…</p>','ledger')+button('download',icon('ArrowDownToLine')+'Export original log','actionlink')
   actions=pair('Back','return',ok?'Alter a copy':'Verify original',ok?'tamper':'auditback')
 }else if(k==='revoke'){
   main=field(use(94,50),'Stop Nova?','Vercel Sandbox · sbx-17')+card('Revoke access','Stop this run',use('End Nova’s permission to work on T-17. Keep your saved patch and test.','Keep your patch and test.'))
   actions=pair('Cancel','trackback','Revoke','stopped','','warn')
 }else if(k==='offline'){
   main=field(use(102,48),'Signal lost','Last seen in Vercel Sandbox','',true)+card('Find My Agent','Status unknown',use('This device can’t confirm whether Nova stopped. Reconnect before issuing another grant.','Reconnect to confirm the grant.'))
   actions=pair('Activity','audit','Reconnect','reconnect')
 }else{
   const stop=k==='stopped'
   main=field(use(107,48),stop?'Access revoked':'Task declined','T-17 · No active grant','',true)+card('Work saved',stop?'Sandbox stopped':'Rich declined',use('Your patch and failing test are still available on Harsh’s Mac.','Original test and patch saved.'))
   actions=pair('Activity','audit','Send again','retry')
 }
 return top+'<div class="main">'+main+'</div>'+actions
}
function device(k,mini){
 const panel='<div class="panel">'+panelContent(k,mini)+'</div>'
 return mini?'<div class="case"><div class="key"></div><div class="led"></div>'+panel+'</div>':panel
}
const num=n=>String(n).padStart(2,'0')
const params=new URLSearchParams(location.search)
compact=params.get('device')==='esp32'||location.hash.toLowerCase()==='#esp32'||document.body.dataset.device==='esp32'
dark=params.get('theme')==='dark'
q('app').innerHTML='<div id="lab"><header class="deckbar"><div class="brand">'+icon('Radio',26)+'Relay<small>Prototype</small></div>'+
 '<div class="modes" aria-label="Device">'+button('mac',icon('Laptop',17)+'Mac')+button('square',icon('Square',15)+'ESP32')+'</div>'+
 '<div class="cluster">'+button('restart',icon('RotateCcw',16),'tool round','Restart demo')+button('theme',icon('Moon',16),'tool round','Switch appearance')+button('scenes',icon('Grid2x2',16)+'<span>Screens</span>','tool','All screens')+'</div></header>'+
 '<main id="center"><div id="deviceBox"></div></main><footer class="player"><div class="screenControl">'+button('prev',icon('ChevronLeft',19),'circle','Previous screen')+
 '<button id="choose" data-act="scenes" aria-live="polite"></button>'+button('next',icon('ChevronRight',19),'circle','Next screen')+'</div><div class="dots" aria-hidden="true"></div>'+
 '<div class="caption">Simulated handoff · Local ML-DSA-65 signatures · '+button('audit','View log')+'</div></footer>'+
 '<div id="menus" role="dialog" aria-modal="true" aria-label="Choose a screen" hidden><div class="list"><div class="flex" style="justify-content:space-between"><h3>All screens</h3>'+button('close',icon('X'),'circle','Close')+'</div><p class="muted">Jump to a scene to start a fresh demo at that point.</p><div class="choices">'+keys.map((k,i)=>button('scene-'+k,'<b>'+num(i+1)+'</b>'+scenes[k])).join('')+'</div></div></div></div>'
function layout(){
 if(companion)return
 const w=compact?388:386,h=compact?388:516
 const scale=Math.min(1,(innerWidth-32)/w,Math.max(.7,(innerHeight-228)/h))
 const box=q('deviceBox')
 box.style.width=w*scale+'px'
 box.style.height=h*scale+'px'
 box.firstElementChild.style.transform='scale('+scale+')'
}
function render(animate=false){
 document.documentElement.dataset.appearance=dark?'dark':'light'
 document.body.dataset.scene=screen
 const current=keys.indexOf(screen),node=a=>document.querySelector('[data-act="'+a+'"]')
 node('theme').innerHTML=icon(dark?'Sun':'Moon',16)
 node('theme').setAttribute('aria-pressed',String(dark))
 node('square').setAttribute('aria-pressed',String(compact))
 node('mac').setAttribute('aria-pressed',String(!compact))
 q('choose').innerHTML='<small>'+num(current+1)+'</small>'+scenes[screen]+icon('ChevronDown',15)
 document.querySelector('.dots').innerHTML=keys.map((k,i)=>'<i class="'+(i===current?'on':'')+'"></i>').join('')
 document.querySelectorAll('.choices button').forEach((b,i)=>b.classList.toggle('current',i===current))
 q('deviceBox').innerHTML='<div class="wrap">'+device(screen,compact)+'</div>'
 companion?.render({screen,task,dark,selectedDevice,button,icon,pair,row,card,field,head})
 layout()
 if(animate&&!['devices','find'].includes(screen)&&!matchMedia('(prefers-reduced-motion: reduce)').matches){
  document.querySelector('.main').animate([{opacity:.32,transform:'translateY(6px)'},{opacity:1,transform:'none'}],{duration:195,easing:'ease-out'})
 }
}
function navigate(k,log=false){
 if(log)logStep(k)
 screen=k
 render(true)
}
let menuOpener
function menu(visible){
 if(visible)menuOpener=document.activeElement
 q('menus').hidden=!visible
 for(const child of q('lab').children) if(child!==q('menus'))child.inert=visible
 if(visible)document.querySelector('.choices .current').focus()
 else menuOpener?.focus()
}
function act(a){
 if(companion?.handle(a,{screen,task,act,log:()=>demo.exportLog()}))return
 if(a.startsWith('select-')){selectDevice(a.slice(7));navigate('nearby');return}
 if(a.startsWith('scene-')){menu(false);jump(a.slice(6));return}
 switch(a){
  case 'mac':case 'square':compact=a==='square';render();return
  case 'theme':dark=!dark;render();return
  case 'scenes':menu(true);return
  case 'close':menu(false);return
  case 'restart':jump('find');return
  case 'browse':navigate('devices');return
  case 'prev':case 'next':jump(keys[(keys.indexOf(screen)+(a==='next'?1:-1)+keys.length)%keys.length]);return
  case 'identity':idBack=screen;navigate('id');return
  case 'idback':navigate(idBack);return
  case 'dropback':case 'retry':navigate('drop');return
  case 'trackback':navigate('track');return
  case 'skip':choice='inline';demo.append('Harsh',screen==='talk'?'Ended call':'Skipped call',{useDefault:choice});signResult();navigate('results');return
  case 'inline':case 'alert':choice=a;render();document.querySelector('.pick.selected').focus({preventScroll:true});return
  case 'minus':case 'plus':{
   if(count===0&&a==='minus')return
   blocked=a==='plus'&&!canJoin(count)
   if(!blocked)count=Math.min(4,Math.max(0,count+(a==='plus'?1:-1)))
   demo.append('Harsh',a==='plus'?'Tried to add a member':'Removed a member',{members:count,blocked})
   render();return
  }
  case 'resultback':navigate('results');return
  case 'audit':
   if(!['audit','tamper'].includes(screen))returnTo=screen
   navigate('audit');return
  case 'auditback':navigate('audit');return
  case 'return':navigate(returnTo);return
  case 'download':{
   const url=URL.createObjectURL(new Blob([JSON.stringify(demo.exportLog(),null,2)],{type:'application/json'}))
   const a=document.createElement('a');a.download='relay-events.json';a.href=url
   document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),5000);return
  }
  case 'reconnect':demo.append('Relay','Confirmed active run',{task:'T-17',sandbox:'sbx-17'});navigate('track');return
  default:if(keys.includes(a))navigate(a,true)
 }
}
document.addEventListener('click',e=>{
 const el=e.target.closest('button[data-act]')
 if(el)act(el.dataset.act)
 else if(e.target===q('menus'))menu(false)
})
document.addEventListener('keydown',e=>{
 if(e.key==='Escape'&&!q('menus').hidden){menu(false);return}
 if(!q('menus').hidden||e.altKey||e.metaKey||e.ctrlKey)return
 if(['ArrowLeft','ArrowRight'].includes(e.key)){e.preventDefault();act(e.key==='ArrowLeft'?'prev':'next')}
})
let dragging=false
document.addEventListener('dragstart',e=>{
 if(!e.target.closest('.ticket'))return
 dragging=true;e.dataTransfer.setData('text/plain','T-17');e.dataTransfer.effectAllowed='move'
})
document.addEventListener('dragover',e=>{
 if(!dragging)return
 const to=e.target.closest('[data-target]')
 document.querySelector('[data-target]')?.classList.toggle('dropover',!!to)
 if(to)e.preventDefault()
})
document.addEventListener('drop',e=>{
 if(dragging&&e.target.closest('[data-target]')){e.preventDefault();dragging=false;act('packet')}
})
document.addEventListener('dragend',()=>{dragging=false;document.querySelector('.dropover')?.classList.remove('dropover')})
window.addEventListener('resize',layout)
if(params.has('inspect'))window.relayTest={jump,device,scenes,act,icon,snapshot:()=>demo.exportLog(),verify}
if(params.has('screen'))jump(params.get('screen'))
else render()
