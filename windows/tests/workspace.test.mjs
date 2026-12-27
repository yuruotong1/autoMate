import test from 'node:test'
import assert from 'node:assert/strict'
import {mkdtempSync,writeFileSync,readFileSync,rmSync,readdirSync} from 'node:fs'
import {join} from 'node:path'
import {tmpdir} from 'node:os'
import {createHash,generateKeyPairSync,sign} from 'node:crypto'
import {example,review,summary,dateOf} from '../ui/review.mjs'
import {createStore} from '../store.cjs'
import updates from '../updates.cjs'

function folder(t){
  const dir=mkdtempSync(join(tmpdir(),'tongmu-'))
  t.after(()=>rmSync(dir,{recursive:true,force:true}))
  return dir
}
test('Examples exercise the real review and copied summaries omit source details',()=>{
  const report=review({text:example(false)+'\n项目编号：AC-11',title:'private.docx'})
  assert.deepEqual(report.issues.map(i=>i.line),[5,6])
  assert.equal(report.project,'AC-11')
  assert.doesNotMatch(summary(report),/AC-11|private|温度记录仪/)
  assert.equal(review({text:example(true)}).issues.length,0)
})
test('Fragments skip unseen fields, manual checks work without a project',()=>{
  const text='适用范围：空载'
  assert.equal(review({text}).scene,null)
  assert.equal(review({text,scene:'plan',partial:true}).checked,1)
  const report=review({text,scene:'plan'})
  assert.equal(report.issues.length,8)
  assert.equal(report.values.适用范围,'空载')
  assert.equal(review({text:'项目编号：甲\n项目编号：乙\n'+example(true)}).project,'')
})
test('Meeting rows retain missing cells, dates and owners without guessing',()=>{
  const text='会议纪要\n| 负责人 | 待办事项 | 截止日期 |\n| --- | --- | --- |\n| 小周 | 调研 | 明天 |\n| | 寄样 | 2026-02-30 |'
  const report=review({text,now:new Date(2026,11,31)})
  assert.deepEqual(report.tasks,[{owner:'小周',title:'调研',due:'2027-01-01'},{owner:'',title:'寄样',due:''}])
  assert.equal(dateOf('2028年2月29日'),'2028-02-29')
  assert.equal(dateOf('12月31日'),'')
})
test('Recover the latest save and refuse to overwrite two damaged copies',t=>{
  const dir=folder(t),file=join(dir,'workspace.json'),store=createStore(dir)
  const {state}=store.load()
  state.drafts.push({title:'草稿',text:'原文'})
  store.save(state)
  writeFileSync(file,'{')
  assert.deepEqual(createStore(dir).load(),{state,recovered:true})
  writeFileSync(file,'{')
  writeFileSync(file+'.recovery','[]')
  const failed=createStore(dir)
  assert.equal(failed.load().readOnly,true)
  assert.throws(()=>failed.save(state))
})
test('Update binds release, repo, digest and notes and cleans failed downloads',async t=>{
  const dir=folder(t)
  const {privateKey,publicKey}=generateKeyPairSync('ed25519')
  const key=Buffer.from(publicKey.export({format:'jwk'}).x,'base64url').toString('base64')
  const config={repo:'test/repo',version:'0.6.0',key,build:28}
  const bytes=Buffer.from('MZ-test')
  const m={repo:config.repo,version:'0.6.0',build:29,size:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex'),notes:'更新'}
  m.signature=sign(null,updates.payload(m),privateKey).toString('base64')
  for(const changes of [{build:30},{repo:'other/repo'},{notes:'bad'},{size:2},{sha256:'0'.repeat(64)}])
    assert.throws(()=>updates.validate({...m,...changes},config))
  assert.equal(updates.validate(m,{...config,build:29}),null)
  assert.equal(updates.validate(m,{...config,version:'1.0.0'}),null)
  for(const bad of ['MZ-bad!','wrong-size','short']){
    await assert.rejects(updates.download(m,config,dir,async()=>new Response(bad)))
    assert.deepEqual(readdirSync(dir),[])
  }
  const file=await updates.download(m,config,dir,async url=>{
    assert.equal(url,'https://github.com/test/repo/releases/download/desktop-v0.6.0-29/Tongmu-0.6.0-29-win-x64.exe')
    return new Response(bytes)
  })
  assert.deepEqual(readFileSync(file),bytes)
})
