// Use a generated meeting form, never a desktop capture. Pass the fixture explicitly.
import {readFileSync} from 'node:fs'
import {spawnSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const dir=resolve(process.argv[2],'Contents')
const jpeg=readFileSync(process.argv[3]).toString('base64')
const req=[{manual:true,jpeg,text:'窗口标题是什么？只说标题。'},
 {manual:true,jpeg,text:'圈出截止日期，告诉我这里填了日期吗？'},
 {jpeg,text:'不要启动对话'},
 {manual:true,jpeg,text:'框出负责人和截止日期，简短回答。'}]
const result=spawnSync(dir+'/MacOS/node',[dir+'/Resources/assist/desktop.mjs'],{
  input:req.map(x=>JSON.stringify(x)).join('\n')+'\n',encoding:'utf8',timeout:55000})
assert.equal(result.status,0,result.stderr)
const out=result.stdout.trim().split('\n').map(x=>JSON.parse(x))
console.log(out)
assert.equal(out[0].via,'gemma4-vision')
assert.match(out[0].answer,/例会纪要/)
assert.equal(out[1].via,'gemma4-vision')
assert.equal(out[1].box?.length,4)
assert.notEqual(out[2].state,'chat')
assert.equal(out[3].box?.length,4)
assert.equal(out[3].others?.length,1)
