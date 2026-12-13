import {readFileSync as read} from 'node:fs'
import {launch} from './browser.mjs'
const {page,browser}=await launch()
try {
 const {panels,names,icons}=await page.evaluate(()=>{
  const {act,device,scenes,icon,jump}=window.relayTest
  const panels={}
  function capture(){
   const k=document.body.dataset.scene
   panels[k]=[device(k,false),device(k,true)]
  }
  capture()
  for(const action of ['devices','select-rich','intro','identity','drop','packet','receive','track','call','talk','results','preview','plus','approved','audit','tamper']){
   act(action);capture()
  }
  for(const scene of ['revoke','stopped','declined','offline']){jump(scene);capture()}
  const icons=Object.fromEntries(['Radio','Laptop','Square','Wifi','KeyRound','ShieldCheck','Lock','Check','CircleCheck','History','Phone','Users','ShieldX','FileCode2','Grid2x2'].map(k=>[k,icon(k,k==='Radio'?24:19)]))
  return {panels,names:scenes,icons}
 })
 const stylesheet=read('relay.css','utf8')+read('print.css','utf8')
 const keys=Object.keys(names)
 const num=n=>String(n).padStart(2,'0')
 const idx=k=>num(keys.indexOf(k)+1)
 const link=(url,copy)=>'<a href="'+url+'">'+copy+'</a>'
 const guide=link('https://sleigh-backlog-deck.vercel.app/guide','Hackathon guide')
 const waveshare=link('https://docs.waveshare.com/ESP32-S3-Touch-LCD-1.54','Waveshare ESP32-S3 Touch LCD 1.54')
 const muse=link('https://www.meta.com/muse-charm/','Meta Muse Charm')
 const fips=link('https://csrc.nist.gov/pubs/fips/204/final','NIST FIPS 204')
 const noble=link('https://github.com/paulmillr/noble-post-quantum','@noble/post-quantum')
 const halo='<div class="halo"><i></i><i></i><i></i><i></i></div>'
 function mount(k,s=.8,mini=false,dark=false){
  return '<div class="mount" data-appearance="'+(dark?'dark':'light')+'" style="width:'+(mini?388:386)*s+'px;height:'+(mini?388:516)*s+'px"><div class="wrap" style="transform:scale('+s+')">'+panels[k][Number(mini)]+'</div></div>'
 }
 const sheets=[]
 function sheet(cat,tag,content,footer,cls='',dark=false){
  sheets.push('<section class="sheet '+cls+'" data-appearance="'+(dark?'dark':'light')+'"><header class="ribbon"><div class="brand">'+icons.Radio+'Relay <div class="category">'+cat+'</div></div><div class="tag">'+tag+'</div></header>'+content+'<footer class="folio"><span>'+footer+'</span><span class="pageNumber">'+num(sheets.length+1)+' / #pages#</span></footer></section>')
 }
 const heading=(h,p)=>'<div class="heading"><h2>'+h+'</h2><p class="lead">'+p+'</p></div>'
 function figure(k,t,p,mini=false,dark=false,s=.8){
   return '<div class="specimen '+(mini?'sq':'')+'">'+mount(k,mini?.82:s,mini,dark)+'<div class="note"><h4><em>'+idx(k)+'</em>'+t+'</h4><p>'+p+'</p></div></div>'
 }
 function three(cat,tag,h,p,arr,footer,dark=false){
   const gallery=arr.map(args=>figure(...args)).join('')
   sheet(cat,tag,heading(h,p)+'<div class="triptych">'+gallery+'</div>',footer,'',dark)
 }
 const section=(i,h,p,tag='article')=>'<'+tag+'><h4>'+icons[i]+h+'</h4><p>'+p+'</p></'+tag+'>'
 sheet('Product design handoff','Sleigh the Backlog  /  13 Dec 2026',
  halo+'<div class="frontcopy"><div class="tiny">October  /  Interaction prototype</div><h1>Relay</h1><strong>AirDrop for agents.</strong><p class="desc">Drop a half-finished fix onto a teammate’s agent. Get back a preview you can try.</p><div class="devices"><span class="flex">'+icons.Laptop+'Mac</span><span class="flex">'+icons.Square+'Square ESP32</span></div></div>'+
  '<div class="coverback">'+mount('intro',1.05)+'</div><div class="coverfront">'+mount('track',.71,true,true)+'</div>',
  keys.length+' screens on each device &nbsp; · &nbsp; Offline prototype &nbsp; · &nbsp; Simulated agents and hardware','cover')
 sheet('Find My','Nearby devices  /  Mac + ESP32',
  heading('Find a device nearby.','Start with a quiet map. Tap Find Nearby and three devices pop up around the blue dot, one at a time.')+
  '<div class="triptych">'+
   figure('find','Start the search','Tap Find Nearby to reveal devices sharing agents. The map stays in place as the pins appear.')+
   figure('devices','Choose a device','Tap Harsh’s Muse, Rich’s Mac or X’s Mac to meet Nova. Tap the device name on Discover to change your choice.')+
   '<div class="square-pair">'+mount('find',.64,true)+mount('devices',.64,true,true)+'</div></div>',
  'Discovery is simulated. The illustrated map uses no location data. Choosing a device grants no project access.','discovery-page')
 three('NameDrop','Identity  /  Mac','Meet Nova.',
  'Rich shares his Factory Droid with Harsh. Saving Nova as a contact gives Harsh a way to ask for help.',
  [['nearby','Discover','Nova sits in the center. The other agents give a sense of who else is nearby.'],
   ['intro','Add a contact','Keep Rich’s name and Nova’s role together so Harsh knows who will get the request.'],
   ['id','Check the identity','View the demo key ID and owner. Project access stays off until Rich accepts a task.']],
  'The nearby list and owner badge are simulated. Each new run generates a new demo key.')
 three('AirDrop','Handoff  /  Mac','Drop one task.',
  'The sign-up form accepts five people on a four-person team. Harsh already has a failing test and a partial fix.',
  [['drop','Pick up T-17','Drag the task onto Nova or tap the card. The same task ID follows the work.'],
   ['packet','Review what travels','Harsh sends a test, a patch and a brief. Leave secrets and chat history behind.'],
   ['receive','Ask Rich first','Rich can decline or allow one ten-minute sandbox run. He grants no production access.']],
  'Prototype scope &nbsp; · &nbsp; The test, patch and brief are built-in samples. The browser never reads project files.')
 three('Find My Agent','Status & control  /  Mac','Know where the work is.',
  'Follow the task from Harsh to Rich to the sandbox. The route shows where the code runs and who can stop it.',
  [['track','Follow the run','Keep the task ID, active sandbox and access level visible. Tap Signed activity for the log.'],
   ['revoke','Confirm a stop','Say exactly what ends and which files remain. Cancel takes Harsh back to the active run.'],
   ['stopped','Keep the work','Preserve the original patch and test. Sending again requires a fresh decision from Rich.']],
  'For a live build, wait for the service to confirm revocation. A lost connection should show “Status unknown.”')
 three('FaceTime for agents','Optional interaction  /  Mac + ESP32','A call for one decision.',
  'Nova can fix the limit but needs a design choice. Harsh can answer the call or let Nova use the default.',
  [['call','The question rings','Show the question before Harsh answers. The default puts the warning below the roster.',false,true],
   ['talk','Pick a placement','Choose a banner or an inline warning. Tap Send choice to update the preview.',false,true],
   ['call','Answer on the square','Keep the same caller and decision. A paired Mac could handle live audio in a later build.',true,true]],
  'The waveform and call are simulated. The prototype uses no camera, microphone or Apple calling service.',true)
 three('Preview & approval','Result  /  Mac','Try adding a fifth person.',
  'Nova returns the result. Harsh should be able to prove the fix himself before he approves it.',
  [['results','Read the checks','Four people fit. A fifth is blocked. The temporary grant ends when Nova returns the result.'],
   ['preview','Try it yourself','Tap Remove, then Add twice. The fourth member joins. The fifth sees the warning where Harsh chose.'],
   ['approved','Approve the preview','Record the decision against T-17. Production stays unchanged until a separate release.']],
  'The preview is interactive. The test run, Board update and production boundary are simulated.')
 sheet('Square companion','Hardware concept  /  ESP32-S3',
  halo+'<div class="hero-device">'+mount('nearby',1.16,true,true)+'</div><div class="case-details">240 × 240 logical pixels &nbsp; · &nbsp; Enlarged for review</div>'+
  '<div class="hardware"><div class="tiny">Companion display</div><h2>Nova, in your<br>pocket.</h2><p class="lead">The same orb, owner and action buttons fit a square touchscreen. Tap a task in place of dragging it.</p><div class="features">'+
   section('Square','Display target','Design for a 1.54-inch, 240 × 240 touch panel. The frame, side button and status light illustrate the enclosure.')+
   section('Laptop','Split the work','Render the compact screens in LVGL on the ESP32. Let a paired Mac manage credentials, signing and calls. The sandbox runs the code.')+
   section('Wifi','When the signal drops','Show the last known state. Reconnect and confirm the active grant before enabling another handoff.')+
  '</div></div>','Target board &nbsp; '+waveshare+' &nbsp; · &nbsp; Form reference &nbsp; '+muse+' &nbsp; · &nbsp; Browser model only','charm',true)
 sheet('Signed activity','Post-quantum signatures  /  Local demo',
  heading('Catch a changed receipt.','In Activity, choose “Alter a copy” to change the final action from approving a preview to shipping it.')+
  '<div class="proof">'+figure('audit','Verify the run','Export the original JSON with its public keys and signed events.',false,false,.85)+
   figure('tamper','Change one action','Verification rejects the edited copy. Verify original returns to the intact log.',false,true,.85)+'</div>'+
  '<div class="info">'+
   section('KeyRound','What runs today','ML-DSA-65 signs each recorded action with a temporary key for Harsh, Rich, Nova or Relay. All four keys live in one browser.','section')+
   section('History','What the signature covers','Each event binds the signer, run, time and previous event hash. The log includes the sample files, the chosen warning and the SHA-256 hash of the approved preview details.','section')+
   section('ShieldCheck','What a live build needs','Verify owners independently, separate their keys, sign real build artifacts and save the final log hash elsewhere. A local log alone cannot establish identity or rule out replacement.','section')+
  '</div>','Signature standard &nbsp; '+fips+' &nbsp; · &nbsp; Browser library &nbsp; '+noble+' &nbsp; · &nbsp; Signing provides integrity. It does not encrypt the data.','signed')
 const step=(time,title,body)=>'<div class="timing"><b>'+time+'</b><div><h4>'+title+'</h4><p>'+body+'</p></div></div>'
 sheet('Demo plan','Team walkthrough  /  Three minutes',
  heading('Pass the bug. Keep the context.','“I have to go. Can your agent finish this?” Start with the five-person bug and end on a working four-person form.')+
  '<div class="run-grid"><div>'+
  step('0:00','Show the failure','In the live build, add a fifth person to the broken form. Open Board task T-17 with the failing test.')+
  step('0:25','Hand it off','Tap Find Nearby and pick Rich’s Mac. Add Nova, drag T-17 onto the orb and send it. Have Rich accept.')+
  step('0:55','Follow Nova','Point to the active sandbox. If time allows, take the call and choose the banner so everyone can spot it later.')+
  step('1:30','Let someone try','Open the preview. Invite a teammate to remove one person, then add two. The second addition should fail.')+
  step('2:30','Show who approved','Approve the preview. Open Activity, change a copy of the log and show the failed verification.')+
  '</div><div class="runbox info"><div class="tiny">Engineering handoff</div><h3>Build the transfer first.</h3>'+
   section('Grid2x2','Use the prototype','Open either HTML file locally. Switch devices mid-task. The screen picker and arrows start a fresh run.')+
   section('FileCode2','Connect the real services','Start a Factory Droid workstream from Vercel Board. Run the test in Vercel Sandbox and attach a Vercel Preview to the same task.')+
   section('CircleCheck','Check the handoff','After Rich accepts, close Harsh’s laptop. Verify the exact test and patch survived. Measure time to the passing preview.')+
   section('Phone','If time allows','Add the companion hardware and live audio after the transfer works across two machines.')+
  '</div></div>','Build plan &nbsp; · &nbsp; '+guide+' &nbsp; · &nbsp; The offline demo plays both roles on a single device.','run')
 const appendix=[
  ['Discover and send','03 – 08',false],
  ['Follow and approve','09 – 14',true],
  ['Verify, stop and recover','15 – 20',false]
 ]
 appendix.forEach(([title,label,dark],i)=>{
  const cells=keys.slice(2+i*6,2+i*6+6).map(k=>'<div>'+mount(k,.655,true,dark)+'<div class="atlas-title"><em>'+idx(k)+'</em>'+names[k]+'</div></div>').join('')
  sheet('Square screen reference','ESP32  /  '+label,'<h2>'+title+'</h2><div class="atlasgrid">'+cells+'</div>',
   ['Tap the task to review it. Tap Send to Nova only after checking the manifest.','The call is optional. Use default continues with the warning below the roster.','A declined request, a revoked grant and a disconnected device are three different states.'][i],'atlas',dark)
 })
 const html='<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Relay — Design handoff for Mac and ESP32</title><style>'+stylesheet+'</style></head><body>'+sheets.join('').replaceAll('#pages#',num(sheets.length))+'</body></html>'
 // Print the example devices at 240 dpi. All design notes, titles and links stay vector.
 const capture=await browser.newPage({viewport:{width:1200,height:850},deviceScaleFactor:2.5,offline:true,reducedMotion:'reduce'})
 await capture.emulateMedia({media:'print'})
 await capture.setContent(html)
 await capture.evaluate(()=>{document.body.classList.add('render');return document.fonts.ready})
 const plates=[]
 for(let i=0;i<sheets.length;i++){
  const bitmap=await capture.locator('.sheet').nth(i).screenshot({type:'jpeg',quality:94,animations:'disabled'})
  plates.push('data:image/jpeg;base64,'+bitmap.toString('base64'))
 }
 await capture.close()
 await page.setViewportSize({width:1200,height:850})
 await page.emulateMedia({media:'print'})
 await page.setContent(html,{waitUntil:'load'})
 await page.evaluate(async plates=>{
  document.body.classList.add('final-print')
  const images=Array.from(document.querySelectorAll('.sheet')).map((sheet,i)=>{
   const plate=new Image();plate.className='plate';plate.src=plates[i]
   plate.alt=Array.from(sheet.querySelectorAll('.mount')).map(node=>node.textContent).join(' / ')
   sheet.prepend(plate)
   return plate.decode()
  })
  await Promise.all(images)
  await document.fonts.ready
 },plates)
 const risks=await page.evaluate(()=>Array.from(document.querySelectorAll('.sheet')).flatMap((s,i)=>{
  const footer=s.querySelector('.folio').getBoundingClientRect()
  return Array.from(s.querySelectorAll('.specimen,.heading,.hardware,.case-details,.run-grid,.info,.atlasgrid,.mount,.coverfront,.coverback,.hero-device')).flatMap(n=>{
   const r=n.getBoundingClientRect()
   return r.bottom>footer.top-8||r.right>1185||r.left<15?[{page:i+1,n:n.className,margin:Math.round(footer.top-r.bottom)}]:[]
  })
 }))
 console.log(sheets.length+' pages. Placement risks:',risks)
 await page.pdf({path:'dist/Relay-Design-Handoff.pdf',printBackground:true,preferCSSPageSize:true,outline:true,tagged:true})
}finally{await browser.close()}
