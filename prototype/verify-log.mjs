import {readFile} from 'node:fs/promises'
import {verify} from './receipts.js'

if(!process.argv[2]){
 console.error('Pass the path of an exported relay-events.json as the first argument.')
 process.exitCode=2
}else{
 try{
  const log=JSON.parse(await readFile(process.argv[2],'utf8'))
  if(!verify(log))throw new Error('Verification failed')
  console.log('Verified '+log.events.length+' linked ML-DSA-65 signatures against the included demo keys.')
  console.log('Final SHA-256 hash',log.root)
  console.log('This check does not establish the identities of the signers.')
 }catch(e){
  console.error(e.message)
  process.exitCode=1
 }
}
