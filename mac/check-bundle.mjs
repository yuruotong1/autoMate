import {readdirSync,readFileSync,lstatSync,realpathSync,readlinkSync,existsSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {spawnSync} from 'node:child_process'
import assert from 'node:assert/strict'
import {homedir} from 'node:os'

const root=resolve(process.argv[2],'Contents')
const res=join(root,'Resources')
const bin=join(root,'MacOS')
const info=spawnSync('/usr/bin/plutil',['-convert','json','-o','-',join(root,'Info.plist')],{encoding:'utf8'})
assert.equal(info.status,0,info.stderr)
const plist=JSON.parse(info.stdout)
assert.equal(plist.CFBundleIdentifier,'local.tongmu.mini')
assert.equal(plist.LSUIElement,true)
assert.equal(plist.CFBundleDocumentTypes.length,1)
const [files]=plist.CFBundleDocumentTypes
assert.equal(files.CFBundleTypeRole,'Viewer')
assert.equal(files.LSHandlerRank,'Alternate')
for(const type of ['org.openxmlformats.wordprocessingml.document','com.adobe.pdf','public.png','net.daringfireball.markdown']){
  assert.ok(files.LSItemContentTypes.includes(type),type)
}
assert.ok(!files.LSItemContentTypes.includes('public.data'))
assert.deepEqual(readdirSync(bin).sort(),['Tongmu','node'])
for(const file of ['Node-LICENSE','Dependencies.txt','LICENSE','samples.json']){
  assert.ok(existsSync(join(res,file)))
}
assert.equal(existsSync(join(res,'assist/router')),false)
for(const path of readdirSync(root,{recursive:true})){
  const file=join(root,path)
  const stat=lstatSync(file)
  if(stat.isSymbolicLink()){
    const framework=join(root,'Frameworks/Sparkle.framework/')
    assert.ok(file.startsWith(framework) && !readlinkSync(file).startsWith('/') &&
      (realpathSync(file)+'/').startsWith(join(realpathSync(framework),'Versions/B/')),path)
  }
  assert.doesNotMatch(path,/(?:^|\/)(?:\.env|\.git|\.DS_Store|outputs|records\.json(?:\.[^/]+)?|\.write-[^/]+|[^/]+\.(?:litertlm|onnx|gguf|sqlite|pem|p12))$/i)
  if(stat.isFile())assert.ok(!readFileSync(file).includes(Buffer.from(homedir()+'/')),'Personal path in '+path)
}
const queries=['检查测试记录','检查会议纪要','先别检查会议纪要','你好','不匹配的提问']
const result=spawnSync(join(bin,'node'),[join(res,'assist/desktop.mjs')],{
  input:queries.map(text=>JSON.stringify({manual:true,text})).join('\n')+'\n',encoding:'utf8',
  timeout:45000,cwd:root,env:{PATH:'/usr/bin:/bin',HOME:homedir()}
})
assert.equal(result.status,0,result.stderr)
const replies=result.stdout.trim().split('\n').map(s=>JSON.parse(s))
assert.deepEqual(replies.map(r=>r.i??r.state),[0,1,'paused','chat','chat'])
assert.equal(replies.at(-1).via,'basic')
assert.match(replies.at(-1).answer,/工作台/)
console.log('PASS private path, runtime, model exclusion and offline response checks')
