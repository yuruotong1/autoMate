import {readFileSync,writeFileSync} from 'node:fs'
import {spawn,spawnSync} from 'node:child_process'
import {createInterface} from 'node:readline'
import {join} from 'node:path'
import {cases} from './cases.mjs'
import {challenge} from './challenge.mjs'
import {gate,predict} from './policy.mjs'
import {region} from '../../match.mjs'
import {hub} from '../../assist/hub.mjs'
const dir=process.argv[2]
const hard=process.argv.includes('--hard')
const screens=hard?challenge:cases.filter(r=>r.source==='screen')
const profiles=JSON.parse(readFileSync(new URL('profiles.json',import.meta.url)))
const render=spawnSync(join(dir,'render'),[dir],{input:JSON.stringify(screens.map(r=>r.text)),encoding:'utf8'})
if(render.status!==0)throw Error(render.stderr+String(render.error??''))
let worker,answers
async function infer(text){
 if(!worker){
   worker=spawn('python3',['experiments/router/bge.py',dir,'--stream'],{stdio:['pipe','pipe','inherit']})
   answers=createInterface({input:worker.stdout})[Symbol.asyncIterator]()
   worker.stdin.write(JSON.stringify({profiles})+'\n')
 }
 worker.stdin.write(JSON.stringify(text)+'\n')
 const line=await answers.next()
 if(line.done)throw Error("no answer")
 return JSON.parse(line.value)
}
const start=performance.now(),m=await hub()
const startupMs=performance.now()-start
const rows=[]
try{
 for(const [i,row] of screens.entries()){
   const jpeg=readFileSync(join(dir,'sample-'+i+'.jpg')).toString('base64')
   const t0=performance.now()
   const text=region(await m.call('window_text',{jpeg}))
   const t1=performance.now()
   const decoded={...row,text}
   const {allowed,rule,keyword}=gate(decoded)
   const used=allowed&&rule<0
   const routed=used?predict(decoded,await infer(text)).combined:rule
   const elapsed=performance.now()-t0
   rows.push({index:i,expected:row.expected,text,used,keyword,rule,routed,ms:elapsed,ocrMs:t1-t0})
 }
}finally{worker?.stdin.end();await m.close()}
const yes=rows.filter(r=>r.expected!==-1),no=rows.filter(r=>r.expected===-1)
const sorted=rows.map(r=>r.ms).sort((a,b)=>a-b)
const percentile=p=>sorted[Math.ceil(sorted.length*p)-1]
const summary={startupMs,ocrFirst:rows[0].ocrMs,fromFirstModelCall:rows.find(r=>r.used)?.ms,
 median:percentile(.5),p95:percentile(.95),max:sorted.at(-1),calls:rows.filter(r=>r.used).length}
for(const key of ['keyword','rule','routed']){
 summary[key]={correct:yes.filter(r=>r[key]===r.expected).length,miss:yes.filter(r=>r[key]<0).length,
   wrong:yes.filter(r=>r[key]>=0&&r[key]!==r.expected).length,falseAlarm:no.filter(r=>r[key]>=0).length}
}
console.log(summary)
for(const row of rows.filter(r=>r.routed!==r.expected))console.log(row.index,row.expected,row.routed,row.text.replaceAll('\n',' '))
writeFileSync(join(dir,hard?'hard.json':'screen.json'),JSON.stringify({summary,rows},null,2)+'\n')
