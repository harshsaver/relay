// Local illustration. No device or location permissions are used.
export const nearbyDevices={
 muse:{label:'Harsh’s Muse',kind:'Square'},
 rich:{label:'Rich’s Mac',kind:'Laptop'},
 x:{label:'X’s Mac',kind:'Laptop'}
}

// The same schematic neighborhood stays in place when the pins appear.
const streetMap=`
<svg class="bay-map" viewBox="0 0 400 420" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
 <rect width="400" height="420" fill="var(--water)"/>
 <g transform="rotate(-17 200 194)">
  <path d="M-110 -120H275V51L300 70V99H324V148L360 172V206L379 222V251H395L430 295H530V580H-110Z" fill="var(--land)"/>
  <g fill="var(--dock)">
   <path d="M278 16h58v9h-58zm0 20h44v8h-44zm46 68h41v9h-41zm0 16h55v9h-55zm33 62h42v9h-42zm0 14h26v8h-26zm22 36h46v9h-46z"/>
  </g>
  <g fill="var(--park)">
   <path d="M-105 -32H33V24L4 62H-105Z"/>
   <rect x="135" y="20" width="59" height="62" rx="5"/>
   <path d="M258 91h44v13h21v46l32 23v26h-35l-62-68z"/>
   <path d="M-67 213H5V238H36V296H-67Z"/>
   <rect x="200" y="246" width="57" height="60" rx="4"/>
   <rect x="265" y="314" width="118" height="59" rx="4"/>
  </g>
  <g fill="none" stroke-linejoin="round" stroke-linecap="round">
   <path d="M139 22l52 56m-53 0l51-54m14 225l51 54m-52 0l52-54M-5 240l35 50M280 91l-5 33 50 57h26M265 343h111" stroke="var(--trail)" stroke-width="2"/>
   <g stroke="var(--road)" stroke-width="4">
    <path d="M-31 -70V235M-31 294V500M1 -70V235M1 296V500M33 -70V510M65 -70V500M97 -70V500M129 -70V500M161 -70V16M161 84V500M193 -70V500M225 -70V243M225 310V500M257 -70V500M289 133V310M289 376V500M321 169V310M321 376V500M353 208V310M353 376V500M385 265V500M417 293V500M449 293V500"/>
    <path d="M-90 -20H260M-90 13H257M-90 48H130M194 48H266M-90 80H279M-90 114H256M-90 146H287M-90 179H318M-90 211H347M-90 244H368M-90 277H-50M33 277H195M260 277H390M-90 310H395M-90 343H258M383 343H499M-90 376H500M-90 409H500M-90 442H500"/>
   </g>
   <path d="M-80 369L-15 320L76 214L124 179L200 134L286 74M-50 83H278M65 -50V500M-20 311H387" stroke="var(--road)" stroke-width="10"/>
   <path d="M270 -40V45Q270 64 284 72L293 78V106H312V140Q312 152 326 162L343 175Q349 180 349 190V198Q349 205 359 214L369 224V246Q369 258 385 263L412 302Q421 312 453 312H530" stroke="var(--road)" stroke-width="9"/>
   <path d="M-80 369L-15 320L76 214L124 179L200 134L286 74" stroke="var(--avenue)" stroke-width="3"/>
  </g>
  <g class="street-text">
   <text x="83" y="118">Union St</text>
   <text x="268" y="248">Bay St</text>
   <text x="80" y="280">Green St</text>
   <text transform="translate(68 199) rotate(-90)">Polk St</text>
   <text transform="translate(260 220) rotate(-90)">Hyde St</text>
  </g>
 </g>
</svg>`

export function discovery(found,mini,button,icon){
 const pins=Object.entries(nearbyDevices).map(([id,{label}])=>
   button('select-'+id,
    '<span class="pin-disc" aria-hidden="true"><span class="pin-hardware"><i></i></span></span><span class="pin-name">'+label+'</span>',
    'device-pin pin-'+id,label)).join('')
 const map='<div class="map-base">'+streetMap+'</div>'
 const locator='<div class="locator" aria-hidden="true"><i></i><i></i><i></i><span></span></div>'
 const area='<div class="main"><div class="map-field">'+locator+(found?pins:'')+'</div></div>'
 const brief=found?'Tap a device to see shared agents.':'Look for devices sharing agents nearby.'
 const action=found
   ?button('find',icon('ChevronLeft',19),'map-back','Back to empty map')
   :'<div class="actions">'+button('devices',icon('Radio',19)+'Find Nearby','go')+'</div>'
 const footer='<div class="map-shelf"><div class="map-caption"><div class="map-heading">'+(found?'3 nearby devices':'Find My')+'</div>'+
   (mini?'':'<p>'+brief+'</p>')+'</div>'+action+'</div>'
 return {map,area,footer}
}
