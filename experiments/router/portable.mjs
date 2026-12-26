// Reuse OCR transcripts, not the classifications produced by the Python tool.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
import {join} from 'node:path'
import {cases} from './cases.mjs'
import {DEFAULTS} from '../../studio-model.mjs'
const [dir,data]=process.argv.slice(2)
let attempts=0
globalThis.fetch=()=>{attempts++;throw Error('Unexpected request')}
const start=performance.now()
const {load,close,suggest}=await import(pathToFileURL(join(dir,'local.mjs')))
const encoder=await load()
const first=await encoder.score(cases[0].text)
assert(first[0]>first[1])
console.log('First score, ms',performance.now()-start)
const times=[]
for(let i=0;i<5;i++)for(const row of cases){
 const t=performance.now()
 await encoder.score(row.text)
 times.push(performance.now()-t)
}
times.sort((a,b)=>a-b)
console.log('Warm',times.length,'p50',times[160],'p95',times[303])
const audit=JSON.parse(readFileSync(join(data,'audit.json')))
for(const group of ['screen','hard']){
 let correct=0,miss=0,wrong=0,fp=0,diff=0
 for(const r of audit[group].results){
  const match=await suggest(DEFAULTS,r.text,true)
  const index=match.i??-1
  if(index!==r.verified)diff++
  if(r.expected<0)fp+=Number(index!==-1)
  else if(index===r.expected)correct++
  else if(index===-1)miss++
  else wrong++
 }
 console.log(group,{correct,miss,wrong,fp,diff})
}
const query='检查下回归验证的证据链完整吗'
const result=await suggest(DEFAULTS,query)
assert.equal(result.via,'bge')
assert.equal(result.i,0)
assert.equal((await suggest([...DEFAULTS].reverse(),query)).i,1)
assert.equal((await suggest([DEFAULTS[1]],query)).state,'none')
assert.equal((await suggest(DEFAULTS,'先别检查测试记录')).state,'paused')
assert.equal((await suggest(DEFAULTS,'测试记录 会议纪要')).state,'tie')
assert.equal((await suggest(DEFAULTS,'帮我查一下咖啡店几点关门')).state,'none')
await close()
assert.equal(attempts,0)
console.log('PASS local-only, reordered defaults, custom fallback, pause, ambiguity and irrelevant input')
