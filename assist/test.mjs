import test from 'node:test'
import assert from 'node:assert/strict'
import {choose,region} from '../match.mjs'
import {DEFAULTS} from '../studio-model.mjs'
import {hub} from './hub.mjs'
import {readFile} from 'node:fs/promises'
for(const [t,expect] of [['测试记录',0],['会议纪要',1],['先别检查测试记录','paused'],['测试记录 会议纪要','tie'],['买咖啡','none'],['不要执行会议纪要','paused']])
 test(t,()=>{const r=choose(DEFAULTS,t);assert.equal(r.i??r.state,expect)})
test('MCP tools',async()=>{
 const m=await hub()
 try{
   assert.equal(m.tools.some(t=>t.id==='write_file'),false)
   assert.match(await m.call('read_text_file',{guide:'meeting'}),/截止日期/)
   await assert.rejects(m.call('read_text_file',{guide:'../outside'}))
   await assert.rejects(m.call('write_file',{}))
   const args={fields:['实际结果','证据编号'],text:'实际结果：导出了两条数据\n证据编号：'}
   assert.deepEqual((await m.call('inspect_fields',args)).missing,['证据编号'])
   assert.deepEqual((await m.call('inspect_fields',{...args,text:args.text+'A1'})).missing,[])
   assert.equal((await m.call('locate_label',{key:'姓名',labels:['姓名','姓名']})).index,-1)
   if(process.env.TEST_IMAGE){
    const rows=await m.call('window_text',{jpeg:(await readFile(process.env.TEST_IMAGE)).toString('base64')})
    const text=region(rows)
    assert.deepEqual((await m.call('inspect_fields',{text,fields:['产品名称','软件版本','测试环境']})).missing,[])
    assert.deepEqual((await m.call('inspect_fields',{text,fields:['预期结果','实际结果','证据编号']})).missing,['证据编号'])
    assert.equal(choose(DEFAULTS,region(rows)).i,0)
    assert.ok((await m.call('locate_label',{key:'证据编号',labels:rows.map(r=>r.text)})).index>=0)
   }
 }finally{await m.close()}
})
