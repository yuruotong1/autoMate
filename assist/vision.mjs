import {McpServer} from '@modelcontextprotocol/sdk/server/mcp.js'
import {StdioServerTransport} from '@modelcontextprotocol/sdk/server/stdio.js'
import {z} from 'zod'
import {createWorker,PSM} from 'tesseract.js'
import {join} from 'node:path'
import {mkdir,copyFile} from 'node:fs/promises'
import {existsSync} from 'node:fs'
let active
async function makeWorker(){
 const langPath=join(import.meta.dirname,'.build','data')
 if(!existsSync(langPath))await mkdir(langPath,{recursive:true})
 for(const code of ['chi_sim','eng']){
   const file=code+'.traineddata.gz'
   if(!existsSync(join(langPath,file)))await copyFile(join(import.meta.dirname,'node_modules/@tesseract.js-data',code,'4.0.0_best_int',file),join(langPath,file))
 }
 const w=await createWorker(['chi_sim','eng'],1,{langPath,cacheMethod:'none',gzip:true,errorHandler:()=>{}})
 await w.setParameters({tessedit_pageseg_mode:PSM.AUTO})
 return w
}
function size(bytes){
 if(bytes.readUInt16BE(0)!==0xffd8)throw Error('expected jpeg')
 for(let i=2;i+9<bytes.length;){
   if(bytes[i++]!==255)break
   const tag=bytes[i++],len=bytes.readUInt16BE(i)
   if(len<2||tag===218)break
   if([192,193,194].includes(tag)){
     const w=bytes.readUInt16BE(i+5),h=bytes.readUInt16BE(i+3)
     if(w&&h&&w<=1800&&h<=1600)return [w,h]
     break
   }
   i+=len
 }
 throw Error('invalid image')
}

// Forms often have several radio buttons on one OCR line. Only split at
// visible gaps or a distinct option marker. Keep the real glyph coordinates.
function labelsOf(line,w,h){
 const labels=[]
 const {y0,y1}=line.bbox
 let group=[]
 function flush(){
   if(!group.length)return
   const left=Math.min(...group.map(a=>a.bbox.x0)),right=Math.max(...group.map(a=>a.bbox.x1))
   labels.push({text:group.map(a=>a.text).join(''),box:[left/w,y0/h,(right-left)/w,(y1-y0)/h],
     confidence:group.reduce((s,a)=>s+a.confidence,0)/group.length/100})
   group=[]
 }
 for(const word of line.words??[]){
   const marker=/^[○◯●□■☑✓✔◉☐”]$/u.test(word.text)
   if(marker||group.length&&word.bbox.x0-group.at(-1).bbox.x1>(y1-y0)*0.75)flush()
   if(!marker)group.push(word)
 }
 flush()
 return labels
}
const api = new McpServer({name:'lark-window',version:'0.1.0'})
const reply=value=>({content:[{type:'text',text:JSON.stringify(value)}]})
api.registerTool('window_text',{description:'识别单帧中文与画面坐标',inputSchema:{jpeg:z.string().max(5300000),labels:z.boolean().optional()}},async({jpeg,labels})=>{
 const data=Buffer.from(jpeg,'base64')
 if(!data.length||data.length>4000000)throw Error('bad image')
 const [w,h]=size(data)
 active??=makeWorker()
 const worker=await active
 const result=await worker.recognize(data,{}, {blocks:true,text:true})
 const rows=[]
 for(const b of result.data.blocks||[])for(const p of b.paragraphs)for(const line of p.lines){
   const {x0,y0,x1,y1}=line.bbox
   const text=line.text.trim().replace(/(?<=[一-龥]) +(?=[一-龥])/g,'').slice(0,500)
   if(!text||rows.length>=200)continue
   const row={text,box:[x0/w,y0/h,(x1-x0)/w,(y1-y0)/h],confidence:line.confidence/100}
   if(labels)row.labels=labelsOf(line,w,h)
   rows.push(row)
 }
 // OCR may return two vertical columns for a key/value form.
 const aligned=[]
 for(const r of rows.sort((a,b)=>a.box[0]-b.box[0])){
   const [x,y,width,height]=r.box
   const prev=aligned.find(a=>{
     const [l,t,w,h]=a.box
     return /[:：]$/.test(a.text)&&!/[：:]/.test(r.text)&&x>=l+w&&x-l-w<0.12&&
       Math.abs(t+h/2-y-height/2)<Math.min(h,height)*0.45
   })
   if(prev){
     if(labels)prev.labels.push(...r.labels)
     prev.text=(prev.text+r.text).slice(0,500)
     prev.box[2]=x+width-prev.box[0]
     prev.confidence=Math.min(prev.confidence,r.confidence)
   }else aligned.push(r)
 }
 return reply(aligned.sort((a,b)=>a.box[1]-b.box[1]))
})
api.registerTool('inspect_fields',{description:'核对可见字段，返回第一个缺项和定位目标',inputSchema:{text:z.string().max(80000),fields:z.array(z.string().max(80)).max(60)}},({text,fields})=>{
 const lines=text.normalize('NFKC').split(/\r?\n/).map(row=>row.trim())
 const missing=fields.filter(key=>!lines.some(line=>{
   const sep=line.search(/[:\t]/)
   if(sep<0||line.slice(0,sep).replace(/\s/g,'')!==key.normalize('NFKC').replace(/\s/g,''))return false
   const v=line.slice(sep+1).trim()
   return v&&!/^(空|待填|未填|待补充?|无|未提供|暂无|[_—.-]+|N\/?A)$/i.test(v)&&!(key==='实际结果'&&/^(正常|通过|符合|合格|pass)$/i.test(v))
 }))
 return reply({missing})
})
api.registerTool('locate_label',{description:'在截图内标记目标，不触发系统操作',inputSchema:{key:z.string().min(1).max(80),labels:z.array(z.string().max(500)).max(200)}},({key,labels})=>{
 const clean=s=>s.normalize('NFKC').replace(/\s/g,'')
 const hits=labels.flatMap((x,i)=>clean(x).split(':')[0]===clean(key)?[i]:[])
 return reply({index:hits.length===1?hits[0]:-1})
})
await api.connect(new StdioServerTransport())
