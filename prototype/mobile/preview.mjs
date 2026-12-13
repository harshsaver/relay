// Serve only the self-contained demo over the Mac's private Wi-Fi interface.
// No directory browsing, telemetry, third-party requests, uploaded files or APIs.
import {createServer} from 'node:http'
import {networkInterfaces} from 'node:os'
import {randomBytes} from 'node:crypto'
import {execFileSync} from 'node:child_process'
import {readFileSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'

const address = networkInterfaces().en0?.find(n=>n.family==='IPv4'&&!n.internal)?.address
if(!/^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)/.test(address||''))throw new Error('Connect the Mac to private Wi-Fi first.')
const token = '/'+randomBytes(22).toString('base64url')
const local = path=>fileURLToPath(new URL(path,import.meta.url))
const path=resolve(process.argv[2]??'Relay-Phone-QR.png')
const demo=readFileSync(local('../dist/RelayPhone.html'))
const server=createServer((req,res)=>{
  res.setHeader('Referrer-Policy','no-referrer')
  res.setHeader('Cache-Control','no-store')
  res.setHeader('X-Content-Type-Options','nosniff')
  res.setHeader('X-Frame-Options','DENY')
  if(req.headers.host!==address+':'+server.address().port || req.url!==token || !['GET','HEAD'].includes(req.method)){
    res.writeHead(404);res.end();return
  }
  res.setHeader('Content-Type','text/html; charset=utf-8')
  res.setHeader('Content-Length',demo.length)
  res.end(req.method==='GET'?demo:undefined)
})
server.listen(0,address,async()=>{
  const url='http://'+address+':'+server.address().port+token
  execFileSync('xcrun',['swift',local('PreviewQR.swift'),path],{input:url})
  const check=await fetch(url)
  if(!check.ok || !Buffer.from(await check.arrayBuffer()).equals(demo))throw Error('Preview did not match build')
  if((await fetch(new URL('/',url))).status!==404)throw Error('Unexpected route')
  console.log('Verified QR code and phone build. Open the QR on the same Wi-Fi.',path)
  console.log('Preview expires at',new Date(Date.now()+3*3600000).toLocaleTimeString(), 'local time.')
  setTimeout(()=>server.close(),3*3600000).unref()
})
