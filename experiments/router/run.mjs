import {readFileSync,writeFileSync} from 'node:fs'
import {spawnSync} from 'node:child_process'
import {cases} from './cases.mjs'
import {predict} from './policy.mjs'
const profiles=JSON.parse(readFileSync(new URL('profiles.json',import.meta.url)))
const input=JSON.stringify({profiles,texts:cases.map(t=>t.text),repeats:5})
const r=spawnSync(process.argv[2],process.argv.slice(3),{input,encoding:'utf8',timeout:90000})
if(r.status!==0)throw Error(r.stderr+String(r.error??''))
const {encoder,dimension,setupMs,firstMs,warmMs,scores}=JSON.parse(r.stdout)
const rows=cases.map((row,i)=>({...row,...predict(row,scores[i]),scores:scores[i]}))
const metrics={}
function summary(group,key){
 const yes=group.filter(t=>t.expected>=0),no=group.filter(t=>t.expected<0)
 return {positive:yes.length,correct:yes.filter(t=>t[key]===t.expected).length,missed:yes.filter(t=>t[key]<0).length,
 wrong:yes.filter(t=>t[key]>=0&&t[key]!==t.expected).length,negative:no.length,falseAlarm:no.filter(t=>t[key]>=0).length}
}
for(const key of ['keyword','semantic','rule','combined']){
 for(const source of ['ask','screen','all']){
   metrics[key+' '+source]=summary(rows.filter(r=>source==='all'||r.source===source),key)
 }
}
const ms=warmMs.flat().sort((a,b)=>a-b)
const timings={encoder,dimension,setupMs,firstMs,warmRuns:ms.length,median:ms[Math.floor(ms.length/2)],p95:ms[Math.ceil(ms.length*.95)-1],calls:rows.filter(r=>r.needsModel).length}
console.log(timings)
console.table(metrics)
for(const t of rows.filter(r=>r.needsModel||r.combined!==r.expected))console.log(t.expected,t.combined,t.scores.map(s=>s.toFixed(2)).join(' '),t.text.replaceAll('\n',' '))
if(process.env.REPORT)writeFileSync(process.env.REPORT,JSON.stringify({timings,metrics,rows},null,2)+'\n')
