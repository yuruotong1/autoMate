// Start a fresh CPU worker per request. Timed until the first scores arrive.
// OS file caches may be warm. No OCR, capture, window detection or UI.
import {readFileSync,writeFileSync} from 'node:fs'
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createInterface} from 'node:readline'
import {join} from 'node:path'
const dir=process.argv[2]
const profiles=JSON.parse(readFileSync(new URL('profiles.json',import.meta.url)))
const {rows}=JSON.parse(readFileSync(join(dir,'screen.json')))
const samples=[]
for(const row of rows.filter(r=>r.used)){
 const t=performance.now()
 const worker=spawn('python3',['experiments/router/bge.py',dir,'--stream'],{stdio:['pipe','pipe','inherit'],timeout:30000})
 const done=once(worker,'close')
 const reader=createInterface({input:worker.stdout})
 worker.stdin.end(JSON.stringify({profiles})+'\n'+JSON.stringify(row.text)+'\n')
 let elapsed
 for await(const line of reader){
   if(JSON.parse(line).length!==3)throw Error('Invalid scores')
   elapsed=performance.now()-t
 }
 if((await done)[0]!==0 || elapsed==null)throw Error('Worker failed')
 samples.push(elapsed)
}
if(!samples.length)throw Error('No requests')
const median=[...samples].sort((a,b)=>a-b)[Math.floor(samples.length/2)]
console.log({samples,median})
writeFileSync(join(dir,'wake.json'),JSON.stringify({samples,median},null,2)+'\n')
