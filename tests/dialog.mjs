// Run against a built app with an optional local Gemma model. No GUI or screen access.
import {spawnSync} from 'node:child_process'
import {join,resolve} from 'node:path'
import assert from 'node:assert/strict'
import {chatMessages} from '../assist/chat.mjs'
const app=resolve(process.argv[2],'Contents')
const queries=[
 {text:'你好'},
 {manual:true,text:'你好'},
 {manual:true,text:'我喜欢什么水果？',history:[['我最喜欢的水果是菠萝。','好的。']]},
 {manual:true,text:'先别检查会议纪要'},
 {manual:true,text:'检查测试记录'},
 {manual:true,text:'帮我看看散会后谁负责，哪天交'}
]
const r=spawnSync(join(app,'MacOS/node'),[join(app,'Resources/assist/desktop.mjs')],{
 input:queries.map(x=>JSON.stringify(x)).join('\n')+'\n',encoding:'utf8',timeout:50000
})
assert.equal(r.status,0,r.stderr)
const answers=r.stdout.trim().split('\n').map(x=>JSON.parse(x))
assert.deepEqual(answers.map(x=>x.state),['none','chat','chat','paused','matched','matched'])
assert.deepEqual(answers.slice(-2).map(x=>x.i),[0,1])
assert.match(answers[1].answer,/你好|您好|嗨/)
if(process.argv.includes('--live')){
 assert.equal(answers[1].via,'gemma4')
 assert.match(answers[2].answer,/菠萝/)
}
const [history,message]=chatMessages('内容\n第二行',Array(5).fill(['问题','回答'])).trim().split('\n')
assert.equal(JSON.parse(history).length,6)
assert.equal(JSON.parse(message).content[0].text,'内容\n第二行')
console.log('PASS manual chat, ambient silence, follow-up, pause, both skills, bounded context',answers[1].via)
