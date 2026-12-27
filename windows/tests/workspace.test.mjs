import test from 'node:test'
import assert from 'node:assert/strict'
import {mkdtempSync,writeFileSync,readFileSync,rmSync,readdirSync} from 'node:fs'
import {join} from 'node:path'
import {tmpdir} from 'node:os'
import {createHash,generateKeyPairSync,sign} from 'node:crypto'
import {example,review,summary,dateOf,quickTask} from '../ui/review.mjs'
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
  for(const networkFailure of [false,true]){
    let calls=0
    const available=await updates.check(config,async(url,options)=>{
      if(++calls===1){
        if(networkFailure)throw Error('offline')
        return new Response('',{status:503})
      }
      assert.equal(options.headers.Accept,'application/vnd.github.raw+json')
      assert.equal(url,'https://api.github.com/repos/test/repo/contents/windows.json?ref=desktop-updates')
      return Response.json(m)
    })
    assert.deepEqual(available,m)
    assert.equal(calls,2)
  }
  let calls=0
  await assert.rejects(updates.check(config,async()=>{
    calls++
    return Response.json({...m,notes:'invalid'})
  }),/签名/)
  assert.equal(calls,1)
  for(const changes of [{build:30},{repo:'other/repo'},{notes:'bad'},{size:2},{sha256:'0'.repeat(64)}])
    assert.throws(()=>updates.validate({...m,...changes},config))
  assert.equal(updates.validate(m,{...config,build:29}),null)
  assert.equal(updates.validate(m,{...config,version:'1.0.0'}),null)
  for(const bad of ['MZ-bad!','wrong-size','short']){
    await assert.rejects(updates.download(m,config,dir,async()=>new Response(bad)))
    assert.deepEqual(readdirSync(dir),[])
  }
  for(const partial of [false,true]){
    for(let i=0;i<12;i++){
      async function* interrupted(){
        if(partial)yield bytes.subarray(0,3)
        assert.equal(readdirSync(dir).some(f=>f.endsWith('.exe')),false)
        throw Error('interrupted')
      }
      await assert.rejects(updates.download(m,config,dir,async()=>({ok:true,body:interrupted()})),/interrupted/)
      assert.deepEqual(readdirSync(dir),[])
    }
  }
  const progress=[]
  const file=await updates.download(m,config,dir,async url=>{
    assert.equal(url,'https://github.com/test/repo/releases/download/desktop-v0.6.0-29/Tongmu-0.6.0-29-win-x64.exe')
    return {ok:true,body:[bytes.subarray(0,3),bytes.subarray(3)]}
  },percent=>progress.push(percent))
  assert.deepEqual(progress,[Math.floor(300/bytes.length),99])
  assert.deepEqual(readFileSync(file),bytes)
  assert.equal(readdirSync(dir).length,1)
  assert.match(file,/\.exe$/)
})

test('Word sections retain evidence lines, decimals and four-cell project rows',()=>{
  const r=review({text:['方法开发计划书','项目编号\tTM-12\t项目名称\t标签试验','一、方法名称','标签边缘清晰度测量',
    '二、需求与缺口','0.2 mm 以内','三、适用范围','样品与打印机','八、验证设计','待补充','九、证据与交付','附原始图像'].join('\n')})
  assert.equal(r.project,'TM-12 · 标签试验')
  assert.equal(r.values.方法名称,'标签边缘清晰度测量')
  assert.equal(r.values.需求与缺口,'0.2 mm 以内')
  assert.equal(r.issues.find(i=>i.field==='验证设计').line,10)
  assert.equal(r.values.证据与交付,'附原始图像')
})
test('Ordinary notes suggest only unfinished tasks and preserve clock time',()=>{
  const text='会议纪要\n行动项\n- 小林负责整理日志，2028年3月8日前完成。\n- [ ] 小周：明天核对样品\n- [x] 会议室已预订'
  const r=review({text,now:new Date(2027,2,7),partial:true})
  assert.deepEqual(r.tasks,[{title:'整理日志',owner:'小林',due:'2028-03-08'},{title:'核对样品',owner:'小周',due:'2027-03-08'}])
  const table='待办事项\t负责人\t截止日期\n整理日志\t小林\t2027-01-12 15:00'
  assert.equal(review({text:table}).tasks[0].time,'15:00')
  assert.equal(review({text:table.replace('15:00','25:00')}).tasks[0].due,'')
  assert.equal(review({text:table.replace('小林\t','')}).tasks.length,0)
  const repeated='待办事项：甲\n截止日期：明天\n待办事项：乙\n负责人：小林\n截止日期：后天'
  assert.deepEqual(review({text:repeated}).tasks.map(t=>t.owner),['','小林'])
})

test('Quick entry previews the due time without rewriting ambiguous instructions',()=>{
  const now=new Date(2026,11,31,8,0)
  assert.deepEqual(quickTask('明天下午3点半提醒我复核报告',now),{title:'复核报告',due:'2027-01-01',time:'15:30',owner:''})
  assert.deepEqual(quickTask('2027-01-02 09:05 小周负责整理日志',now),{title:'整理日志',due:'2027-01-02',time:'09:05',owner:'小周'})
  for(const raw of ['检查明天的报告','明天上午核对','明天25:30整理日志','明天不要提醒我','明天或后天提交','明天的会议安排']){
    assert.equal(quickTask(raw,now).title,raw)
    assert.equal(quickTask(raw,now).due,'')
  }
})
