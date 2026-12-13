import { ml_dsa65 as algo } from '@noble/post-quantum/ml-dsa.js'
import { sha256 } from '@noble/hashes/sha2.js'
const bytes=new TextEncoder()
const stringify=m=>bytes.encode(JSON.stringify(m))
const hex=arr=>Array.from(arr,b=>b.toString(16).padStart(2,'0')).join('')
const base64=arr=>btoa(String.fromCharCode(...arr))
const un64=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0))
export const hash=obj=>hex(sha256(stringify(obj)))
const session=()=>hex(crypto.getRandomValues(new Uint8Array(16)))
const participants=['Harsh','Rich','Nova','Relay']
const version='relay-demo/v1'
export function verify(ledger) {
 try{
  if(ledger.version!==version || !ledger.events.length || ledger.events.length!==ledger.length) return false
  let last='0'.repeat(64)
  for (let n=0;n<ledger.events.length;n++) {
   const item=ledger.events[n],d=item.data,pk=un64(ledger.keys[d.by])
   if (d.domain!==version || d.flow!==ledger.flow || d.roster!==hash(ledger.keys) || d.index!==n+1 || d.previous!==last || !participants.includes(d.by) || !algo.verify(un64(item.signature),stringify(d),pk)) return false
   last=hash(item)
  }
  return ledger.root===last
 }catch{return false}
}
export function newDemo(){
 const pairs=Object.fromEntries(participants.map(p=>[p,algo.keygen()]))
 const keys=Object.fromEntries(participants.map(p=>[p,base64(pairs[p].publicKey)]))
 const flow=session(),events=[]
 function exportLog(){return {version,flow,keys,events,length:events.length,root:hash(events.at(-1))}}
 function append(by,action,details={}){
  const data={domain:version,flow,roster:hash(keys),index:events.length+1,by,action,at:new Date().toISOString(),previous:events.length?hash(events.at(-1)):'0'.repeat(64),details}
  const signature=algo.sign(stringify(data),pairs[by].secretKey)
  if(!algo.verify(signature,stringify(data),pairs[by].publicKey))throw Error('Could not verify the demo event')
  events.push({data,signature:base64(signature)})
 }
 const fp=hex(sha256(pairs.Nova.publicKey)).slice(0,8).toUpperCase()
 append('Relay','Opened Find My',{location:'simulated',access:'none'})
 return {exportLog, append, events, fingerprint:fp.slice(0,4)+' '+fp.slice(4)}
}
