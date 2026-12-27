// Executed on the publishing Mac only, after the tested Windows installer is downloaded.
import {createHash,createPrivateKey,sign} from 'node:crypto'
import {readFileSync,writeFileSync,renameSync} from 'node:fs'
import {join} from 'node:path'
import updates from './updates.cjs'
const [out,keyPath,repo]=process.argv.slice(2)
const {version,build}=JSON.parse(readFileSync(join(out,'release.json')))
const name=updates.installerName({version,build:Number(build)})
const exe=join(out,name)
renameSync(join(out,'Tongmu-'+version+'-win-x64.exe'),exe)
const bytes=readFileSync(exe)
if(bytes.toString('ascii',0,2)!=='MZ')throw Error('Invalid Windows executable')
const seed=Buffer.from(readFileSync(keyPath,'utf8').trim(),'base64')
const key=createPrivateKey({format:'der',type:'pkcs8',
  key:Buffer.concat([Buffer.from('302e020100300506032b657004220420','hex'),seed])})
const sha256=createHash('sha256').update(bytes).digest('hex')
const notes=readFileSync(join(out,'release-notes.txt'),'utf8').trim()
const manifest={version,build:Number(build),repo,notes,size:bytes.length,sha256}
manifest.signature=sign(null,updates.payload(manifest),key).toString('base64')
updates.validate(manifest,{repo,key:process.env.AUTOMATE_UPDATE_PUBLIC_KEY,version,build:0})
writeFileSync(join(out,'windows.json'),JSON.stringify(manifest)+'\n')
writeFileSync(join(out,'SHA256SUMS'),sha256+'  '+name+'\n',{flag:'a'})
