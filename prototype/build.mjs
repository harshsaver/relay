import { readFileSync as read, writeFileSync as write, mkdirSync } from 'node:fs'
import { build } from 'esbuild'
const app = await build({entryPoints:['relay.js'],write:false,bundle:true,minify:true,format:'iife',platform:'browser',target:'es2022',legalComments:'none'})
const css=read('relay.css','utf8')
const licenses=['lucide','@noble/post-quantum','@noble/hashes'].map(name=>name+'\n'+read('node_modules/'+name+'/LICENSE','utf8')).join('\n')
const page='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Relay — AirDrop for agents</title><style>'+css+'</style></head><body><div id="app"></div><script>'+app.outputFiles[0].text.replace(/<\/script/gi,'<\\/script')+'</script><!--'+licenses.replaceAll('--','—')+'--></body></html>'
mkdirSync('dist',{recursive:true})
write('dist/Relay-Prototype.html',page)
write('dist/Relay-ESP32.html',page.replace('<body>','<body data-device="esp32">'))
