// Counterfactual reranking on the *same* OCR output. Does not feed back into replay.
import {readFileSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import {spawnSync} from 'node:child_process'
import {predict,gate} from './policy.mjs'
const dir=process.argv[2]
const profiles=JSON.parse(readFileSync(new URL('profiles.json',import.meta.url)))
const out={}
for (const file of ['screen','hard']){
 const {rows}=JSON.parse(readFileSync(join(dir,file+'.json')))
 const input=JSON.stringify({profiles,texts:rows.map(t=>t.text),repeats:0})
 const p=spawnSync('python3',['experiments/router/bge.py',dir],{input,encoding:'utf8'})
 if(p.status!==0)throw Error(p.stderr)
 const {scores}=JSON.parse(p.stdout)
 const results=rows.map((row,i)=>{
   const query={source:'screen',text:row.text}
   const {semantic,margin}=predict(query,scores[i])
   const allowed=gate(query).allowed
   const top=scores[i][0]>=scores[i][1]?0:1
   const verified=allowed&&margin>=.05&&scores[i][semantic]>=.15?semantic:-1
   return {...row,semantic,verified,top,allowed,scores:scores[i]}
 })
 const pos=results.filter(r=>r.expected>=0), neg=results.filter(r=>r.expected<0)
 const counts={}
 for(const key of ['keyword','rule','routed','semantic','verified','top']){
  counts[key]={correct:pos.filter(r=>r[key]===r.expected).length,missed:pos.filter(r=>r[key]===-1).length,wrong:pos.filter(r=>r[key]>=0&&r[key]!==r.expected).length,falseAlarm:neg.filter(r=>r[key]>=0).length}
 }
 console.log(file,counts,'model calls with verification',results.filter(r=>r.allowed).length)
 out[file]={counts,results}
}
writeFileSync(join(dir,'audit.json'),JSON.stringify(out,null,2)+'\n')
