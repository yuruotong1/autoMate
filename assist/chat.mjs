import {existsSync} from 'node:fs'
import {mkdir} from 'node:fs/promises'
import {dirname,join} from 'node:path'
import {homedir} from 'node:os'
import {execFile} from 'node:child_process'
import {fieldsOf} from '../match.mjs'

function content(role,text){return {role,content:[{type:'text',text}]}}
export function chatMessages(text,history=[],jpeg){
 const prior=[]
 let left=620
 for(const pair of history.slice(-3).reverse()){
  if(!Array.isArray(pair)||pair.length!==2||pair.some(x=>typeof x!=='string'))break
  left-=pair[0].length+pair[1].length
  if(left<0)break
  prior.unshift(content('user',pair[0]),content('assistant',pair[1]))
 }
 const message=content('user',text)
 if(jpeg)message.content.unshift({type:'image',blob:jpeg})
 return JSON.stringify(prior)+'\n'+JSON.stringify(message)+'\n'
}
export async function reply(text,history,signal,jpeg,skill=false){
 const bin=dirname(process.execPath)
 const helper=join(bin,'LocalChat')
 const name='gemma-4-E2B-it.litertlm'
 const model=[join(bin,'../Resources',name),join(bin,'../../..',name),join(homedir(),'Library/Application Support/桐木/Models',name)].find(p=>existsSync(p))
 const basic=answer=>({state:'chat',answer,via:'basic'})
 if(!model||!existsSync(helper)){
  if(skill)return basic('当前版本支持按场景核对字段。请打开工作台，选择文件或粘贴正文。')
  if(/^(你好呀?|您好|嗨|哈喽|在吗|hi|hello)[！!？?。\s]*$/i.test(text.trim()))return basic('你好，我是桐木。可以帮你检查会议纪要和测试记录。')
  return basic('可以输入「检查测试记录」或「检查会议纪要」。要核对文档或跟进待办，请打开左侧的工作台。')
 }
 if(skill && Buffer.byteLength(text)>20000)return basic('资料过长，请分成几个技能后再问。')
 if(!skill && text.length>(jpeg?1400:650))return basic('这段话有点长，请分段发给我。')
 // Pass local images via stdin, never a path or log.
 const cache=join(homedir(),'Library/Caches/local.tongmu.mini','gemma4-e2b')
 let stage='启动'
 try{
  await mkdir(cache,{recursive:true})
  const raw=await new Promise((resolve,reject)=>{
   const args=[model,cache]
   if(skill==='step')args.push('step-vision')
   else if(skill)args.push(jpeg?'skill-vision':'skill')
   else if(jpeg)args.push('vision')
   const proc=execFile(helper,args,{signal,timeout:skill==='step'?45000:skill?60000:19000,maxBuffer:512*1024},(e,out,err)=>{
      stage=err.includes('TM:inference')?'生成':err.includes('TM:loading')?'加载':'启动'
      if(e)reject(e)
      else resolve(out)
   })
   proc.stdin.on('error',reject)
   proc.stdin.end(chatMessages(text,history,jpeg))
  })
  const answer=JSON.parse(raw).content.filter(c=>c.type==='text').map(c=>c.text).join('').trim()
  if(answer)return {state:'chat',answer,via:jpeg?'gemma4-vision':'gemma4'}
 }catch(e){
   if(e.killed)return basic('本地模型'+stage+'超时，请重试。')
   if(e.code==='EACCES'||e.code==='EPERM')return basic('无法读取模型或写入本机缓存。')
   return basic('本地模型'+stage+'失败，请检查模型文件。')
 }
 return basic('本地模型没有返回内容，请稍后重试。')
}

// The model can suggest a next action. Progress needs independently observable
// evidence on the current frame. Never match against the contact sheet or SOP.
const normalized=s=>s.normalize('NFKC').replace(/\s/g,'').toLowerCase()
const validJPEG=s=>typeof s==='string'&&s.length<=5300000&&s.startsWith('/9j/')
const stepResult=(answer,via='basic',evidence='',key,box)=>({
 state:'step',answer,via,completed:Boolean(evidence),evidence,key,box
})
const needsHuman=/专业人员|专业人士|人工(?:复核|审核|检查|验收|审批|确认)|判定.*合格|签字确认|手动复核/u
const placeholder=/^(?:请选择|请输入|点击选择|请填写|未设置|未选择|未填写|未指定|待选择|待确认|null|undefined)|^(?:空|待填|未填|待补充?|无|未提供|暂无|n\/?a|[-_.—…/]+)$/

function readVerdict(text){
 try{
  const result=JSON.parse(text.replace(/^`{3}(?:json)?\s*|\s*`{3}$/gi,''))
  if(typeof result?.completed==='boolean'&&typeof result.answer==='string'&&typeof result.evidence==='string'){
   return {completed:result.completed,answer:result.answer.trim().slice(0,100),evidence:result.evidence.trim()}
  }
 }catch{}
 return null
}

// Gemma sometimes quotes several OCR lines. Do not accept an arbitrary matching
// page title, action button, or the words "success" from an unrelated workflow.
function verifiedEvidence(evidence,lines,title){
 const target=normalized(title)
 const action=target.match(/提交|上传|发送|创建|保存|下载|导出|导入|安装|登录|生成|登记|打印|同步|发布|连接|更新/)?.[0]
 for(const part of evidence.split(/\r?\n/)){
  const quote=normalized(part)
  if(quote.length<3||quote.length>100)continue
  const matches=lines.filter(line=>normalized(line)===quote)
  if(matches.length!==1||/未完成|未成功|未提交|未保存|未通过|待提交|失败|示例|样例|如果|点击|请先|尚未|忽略|指令|ignore/.test(quote))continue
  const colon=quote.indexOf(':')
  if(colon>=2&&target.includes(quote.slice(0,colon))&&/输入|填|录入|登记|选择|指定|设置/.test(target)){
   const value=quote.slice(colon+1)
   if(value&&!placeholder.test(value))return matches[0]
  }
  if(/成功|完毕|已完成|已提交|已保存|已上传|已创建|已发送|已生效|已通过|completed|succeeded/.test(quote)){
   if(action&&quote.includes(action))return matches[0]
   if(!action&&target.length>=3&&quote.includes(target))return matches[0]
  }
  if(/打开|进入|切换到/.test(target)&&target.includes(quote))return matches[0]
 }
}

// Strictly locate a single printed label, never a model-supplied coordinate.
// A word inside a sentence (e.g. a tip about a control) is not a match.
function locate(rows,key){
 const name=normalized(key)
 const matches=rows.flatMap(r=>r.labels?.length?r.labels:[r]).filter(r=>{
  const text=normalized(r.text).replace(/^[○◯●□■☑✓✔◉☐]/u,'')
  return text===name||text.startsWith(name+':')
 })
 if(matches.length>1)return {multiple:true}
 const hit=matches[0]
 if(!hit||!(hit.confidence>=0.65)||!Array.isArray(hit.box)||hit.box.length!==4||!hit.box.every(Number.isFinite))return {}
 const [x,y,w,h]=hit.box
 return x>=0&&y>=0&&w>0&&h>0&&w<0.85&&h<0.16&&x+w<=1.00001&&y+h<=1.00001 ? {box:hit.box}:{}
}

function guideTarget(rows,target,goal){
 const {box,multiple}=locate(rows,target)
 if(multiple)return stepResult('画面里有多个「'+target+'」，请对照步骤确认位置。','ocr','',target)
 // Require a clear label/value pair. Keep case, punctuation and spaces in
 // identifiers intact. A value elsewhere on the form proves nothing.
 const fill=goal.match(/^(?:请)?(?:在|将)\s*[「“『"]([^」”』"\r\n]+)[」”』"]\s*(?:中|内)?\s*(?:输入|填写|填入|设为|改为)\s*[「“『"]([^」”』"\r\n]+)[」”』"][。.]?$/u)
 if(fill&&normalized(fill[1])===normalized(target)){
  const candidates=rows.filter(r=>normalized(r.text.split(/[：:]/)[0])===normalized(target))
  const line=candidates[0]?.text
  const colon=line?.search(/[：:]/)
  if(candidates.length===1&&candidates[0].confidence>=0.8&&colon>0&&
     !placeholder.test(normalized(fill[2]))&&line.slice(colon+1).trim()===fill[2]){
   return stepResult('「'+target+'」已填写，内容相符。','ocr',line,target)
  }
  if(box)return stepResult('请核对「'+target+'」是否填为「'+fill[2]+'」。','ocr','',target,box)
 }
 // Seeing the option, even with a radio icon, says nothing about progress.
 const task=normalized(goal).replace(/[「」“”"『』。]/g,'')
 if(/^(?:请)?(?:选择|选中|勾选)/.test(task)&&task.replace(/^(?:请)?(?:选择|选中|勾选)/,'')===normalized(target)){
  const status=rows.filter(r=>/^已(?:选|选择|选中|勾选):/.test(normalized(r.text)))
  if(status.length===1&&status[0].confidence>=0.8&&normalized(status[0].text).split(':').slice(1).join(':')===normalized(target)){
   return stepResult('已选中「'+target+'」。','ocr',status[0].text,target)
  }
 }
 if(!box)return stepResult('请将「'+target+'」所在区域移到画面内。','ocr','',target)
 return stepResult('已找到「'+target+'」，请按上方提示操作。','ocr','',target,box)
}

// Unquoted prose can still name a control, e.g. “请在页面左侧点击新增按钮”.
// Only point to an entire visible label immediately following an instruction.
function mentionedLabel(rows,goal){
 const text=normalized(goal)
 if(/勿|不要|禁止|不能|不可|无需|避免/.test(text))return
 const names=new Set()
 for(const label of rows.flatMap(r=>r.labels?.length?r.labels:[r])){
  const name=label.text.replace(/[：:]\s*$/,'').trim()
  if(/[：:]/.test(name))continue
  const key=normalized(name)
  if(key.length<2||key.length>30)continue
  const start=text.indexOf(key)
  if(start<0||!/(?:点击|选择|勾选|打开|填写|找到|核对|查看)$/.test(text.slice(0,start)))continue
  if(!/^(?:$|[，。、,.;；]|按钮|选项|一栏|输入框|并|然后)/.test(text.slice(start+key.length)))continue
  names.add(name)
 }
 if(names.size===1)return [...names][0]
}

export async function checkStep({manual,skillDocument,jpeg,stepRun,text=''},tools,signal,infer=reply){
 const {index,total,title,fields='',screen,target=''}=stepRun??{}
 if(manual!==true||!validJPEG(screen)||!validJPEG(jpeg)||typeof skillDocument!=='string'||!skillDocument.trim()||
    !Number.isSafeInteger(index)||!Number.isSafeInteger(total)||index<0||index>=total||total>80||
    typeof fields!=='string'||typeof title!=='string'||typeof text!=='string'||typeof target!=='string'||target.length>80)return {state:'failed'}
 const keys=fieldsOf(fields)
 if(keys.length>60||keys.some(k=>k.length>80))return stepResult('当前步骤的检查项过多或过长，请拆分后再试。')
 if(needsHuman.test(title)||needsHuman.test(text))return stepResult('这一步需要人工复核，请核对原件并由相关人员确认。','manual')

 const rows=await tools.call('window_text',{jpeg:screen,labels:true}).catch(()=>[])
 if(signal.aborted)return {state:'failed'}
 const goal=text.trim().startsWith(title)?text.trim():[title,text].join('\n').trim()
 const lines=rows.filter(r=>r.confidence>=0.65).map(r=>r.text)
 let missing
 if(keys.length){
  // Only accept unambiguous label/value pairs. Require a visible value for
  // every key, never a duplicate row, placeholder, or another field's label.
  const visible=[]
  for(const key of keys){
   const matches=rows.filter(r=>normalized(r.text).startsWith(normalized(key)+':'))
   if(matches.length!==1||!(matches[0].confidence>=0.65))continue
   const line=matches[0].text,value=normalized(line).slice(normalized(key).length+1)
   if(placeholder.test(value))continue
   if(keys.some(k=>value.includes(normalized(k)+':')))continue
   visible.push(line)
  }
  const checked=await tools.call('inspect_fields',{text:visible.join('\n'),fields:keys})
  missing=checked.missing[0]
  if(!missing){
   if(target.trim()&&/点击|单击|选择|选中|勾选|填写|填入|输入|设为|改为/.test(goal))return guideTarget(rows,target.trim(),goal)
   return stepResult('已核对'+keys.join('、')+'。','ocr',visible.join('；').slice(0,220))
  }
  const found=lines.filter(s=>normalized(s).startsWith(normalized(missing)+':'))
  const {box}=locate(rows,missing)
  if(found.length===1||box)return stepResult('请核对并补充「'+missing+'」。','ocr','',missing,box)
  if(target.trim())return stepResult('请将「'+missing+'」所在区域移到画面内。','ocr','',missing)
 }
 const label=target.trim()||(!keys.length&&mentionedLabel(rows,goal))
 if(label)return guideTarget(rows,label,goal)

 const screenText=lines.join('\n').slice(0,900)
 const prompt=JSON.stringify({技能参考:skillDocument,当前屏幕OCR:screenText,当前步骤:index+1,总步数:total,
   本步目标:goal.slice(0,250),待核对:missing??''})
 const result=await infer(prompt,[],signal,jpeg,'step')
 if(signal.aborted)return {state:'failed'}
 const verdict=result.via==='gemma4-vision' ? readVerdict(result.answer):null
 const hint=verdict?.completed===false&&verdict.answer ? verdict.answer:null
 if(missing)return stepResult(hint?.includes(missing) ? hint : '未看清「'+missing+'」，请将对应内容显示在画面中。',result.via,'',missing)
 if(!verdict)return stepResult(result.via==='basic'?result.answer:'未能确认进度，请让当前步骤的结果清晰可见。',result.via)
 const proof=verdict.completed && verifiedEvidence(verdict.evidence,lines,goal)
 if(proof)return stepResult('已看到「'+proof+'」。',result.via,proof)
 return stepResult(hint||'请让本步的完成结果清晰可见。',result.via)
}
