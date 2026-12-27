// Test-only Electron entry point. Nothing in tests/ is packaged. Use the real
// updater and UI with an isolated previous build number and disposable feed.
const {createHash,generateKeyPairSync,sign}=require('node:crypto')
const {readFileSync}=require('node:fs')
const {join}=require('node:path')
const {installerName,payload}=require('../updates.cjs')
const config=require('../generated/build.json')

const install=process.platform==='win32' && process.env.GITHUB_ACTIONS==='true'
const bytes=install?readFileSync(join(__dirname,'..','dist','Tongmu-'+config.version+'-win-x64.exe')):Buffer.from('fixture')
const {privateKey,publicKey}=generateKeyPairSync('ed25519')
const {repo,version,build}=config
config.build=build-1
config.key=Buffer.from(publicKey.export({format:'jwk'}).x,'base64url').toString('base64')
const manifest={repo,version,build,size:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex')}
const url='https://github.com/'+repo+'/releases/download/desktop-v'+version+'-'+build+'/'+installerName(manifest)
globalThis.attempts=0
let reads=0
globalThis.fetch=async address=>{
  if(address==='https://raw.githubusercontent.com/'+repo+'/desktop-updates/windows.json'){
    const item={...manifest,notes:++reads===1?'第一份说明':'第二份说明'}
    item.signature=sign(null,payload(item),privateKey).toString('base64')
    return Response.json(item)
  }
  if(address===url){
    globalThis.attempts++
    if(install)return new Response(bytes)
  }
  throw Error('Unexpected test request')
}
require('../main.cjs')
