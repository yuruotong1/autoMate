import readline from 'node:readline'
import {hub} from './hub.mjs'
import {DEFAULTS} from '../studio-model.mjs'
import {choose,fieldsOf,region} from '../match.mjs'
const m=await hub()
async function respond({text='',jpeg,flows=DEFAULTS,selected,manual=false}){
 if(jpeg){
  const rows=await m.call('window_text',{jpeg})
  text=region(rows)
 }
 const match=selected==null?choose(flows,text):{state:'matched',i:selected}
 if(match.state!=='matched')return {state:match.state}
 const flow=flows[match.i]
 let at=0,key='',note=''
 for(const [i,s] of flow.steps.entries()){
   at=i
   const fields=fieldsOf(s.fields)
   if(!fields.length)break
   const r=await m.call('inspect_fields',{text,fields})
   if(r.missing.length){key=r.missing[0];break}
 }
 const step=flow.steps[at]
 if(step.guide)note=await m.call('read_text_file',{guide:step.guide})
 return {state:'matched',i:match.i,at,key,note}
}
const lines=readline.createInterface({input:process.stdin,terminal:false})
for await(const line of lines){
 let reply
 try{
   const req=JSON.parse(line)
   reply=req.defaults?{flows:DEFAULTS}:await respond(req)
 }catch{reply={state:'failed'}}
 console.log(JSON.stringify(reply))
}
await m.close()
