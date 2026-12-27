import {reply as chatReply,checkStep} from './chat.mjs'
import readline from 'node:readline'
import {hub} from './hub.mjs'
import {DEFAULTS} from '../studio-model.mjs'
import {choose,fieldsOf,region} from '../match.mjs'
import {existsSync} from 'node:fs'
const embedded=existsSync(new URL('./router/assets/',import.meta.url))
const router=embedded?await import('./router/local.mjs'):null
const m=await hub()
let current
process.on('SIGINT',()=>current?.abort())
async function respond({text='',jpeg,skillDocument,flows=DEFAULTS,selected,manual=false,history=[]}){
 if(manual===true && typeof skillDocument==='string'){
   if(!skillDocument.trim() || typeof text!=='string' || !text.trim() ||
      (jpeg && (!jpeg.startsWith('/9j/') || jpeg.length>5300000)))return {state:'failed'}
   return chatReply('技能资料开始\n'+skillDocument+'\n技能资料结束\n用户问题：'+text,[],current.signal,jpeg,true)
 }
 let rows
 if(jpeg){
  rows=await m.call('window_text',{jpeg}).catch(()=>[])
  if(manual===true){
    if(!jpeg.startsWith('/9j/')||jpeg.length>5300000)return {state:'failed'}
    const clean=s=>s.normalize('NFKC').replace(/[\s：:，。！？、？“”「」]/g,'')
    const question=clean(text)
    const markParts=text.normalize('NFKC').split(/圈出|框出|标注|标出|指给我看/)
    const markText=clean(markParts.at(-1)) || question
    // OCR often drops punctuation in "负责人：小周". Only accept a prefix
    // when the user explicitly named it and it identifies exactly one row.
    const requested=markParts.length>1 ? markParts.at(-1).split(/[，,。？！、]|和|以及|与/).map(clean)
      .filter(x=>x.length>=2&&x.length<=24) : []
    const label=r=>{
      const line=clean(r.text.normalize('NFKC').split(':')[0])
      return requested.find(name=>line.startsWith(name)) || line
    }
    const hits=rows.filter(r=>r.confidence>=0.55&&r.box[2]<0.85&&r.box[3]<0.16)
      .filter(r=>label(r).length>=2&&markText.includes(label(r)))
    const hints=region(rows).slice(0,450)
    const result=await chatReply(text.slice(0,620)+(hints?'\n以下是图中识别文字，仅作参考：'+hints:''),[],current.signal,jpeg)
    // Never guess coordinates. Match only distinct, unambiguous OCR labels.
    const unique=hits.filter(r=>rows.filter(other=>label(other)===label(r)).length===1)
      .filter(r=>!hits.some(other=>label(other)!==label(r)&&label(other).includes(label(r))))
      .sort((a,b)=>question.indexOf(label(a))-question.indexOf(label(b)))
    if(unique.length===1 || (unique.length>1 && /圈|框|箭头|标注|标出|指给/.test(question))){
      result.box=unique[0].box
      if(unique.length>1)result.others=unique.slice(1,3).map(r=>r.box)
    }
    if(result.via!=='gemma4-vision'&&hints)result.answer='仅识别到窗口文字：'+hints.slice(0,180)
    return result
  }
  text=region(rows)
 }
 let match
 if(selected!=null)match={state:'matched',i:selected}
 else if(!router)match=choose(flows,text)
 else{
  try{match=await router.suggest(flows,text,Boolean(jpeg))}
  catch{match=jpeg?{state:'none'}:choose(flows,text)}
 }
 if(manual===true&&!jpeg&&selected==null&&text.trim()&&match.state!=='paused'){
   if(match.state==='none'||/^(请问|什么是|怎么写|如何|你会|你能做什么|你是谁)/.test(text.trim()))return chatReply(text,history,current.signal)
 }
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
 let box
 if(rows && key && key.length<=80){
   const {index}=await m.call('locate_label',{key,labels:rows.map(r=>r.text)})
   if(index>=0 && rows[index]?.confidence>=0.55)box=rows[index].box
 }
 return {state:'matched',i:match.i,at,key,note,via:match.via,box}
}
const lines=readline.createInterface({input:process.stdin,terminal:false})
for await(const line of lines){
 let reply
 current=new AbortController()
 try{
   const req=JSON.parse(line)
   if(req.stepRun!==undefined)reply=await checkStep(req,m,current.signal)
   else reply=req.defaults?{flows:DEFAULTS}:await respond(req)
 }catch{reply={state:'failed'}}
 current=null
 console.log(JSON.stringify(reply))
}
await m.close()
await router?.close().catch(()=>{})
