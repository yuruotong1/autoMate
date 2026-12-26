import {existsSync} from 'node:fs'
import {mkdir} from 'node:fs/promises'
import {dirname,join} from 'node:path'
import {homedir} from 'node:os'
import {execFile} from 'node:child_process'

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
export async function reply(text,history,signal,jpeg){
 const bin=dirname(process.execPath)
 const helper=join(bin,'LocalChat')
 const name='gemma-4-E2B-it.litertlm'
 const model=[join(bin,'../Resources',name),join(bin,'../../..',name),join(homedir(),'Library/Application Support/桐木/Models',name)].find(p=>existsSync(p))
 const basic=answer=>({state:'chat',answer,via:'basic'})
 if(!model||!existsSync(helper)){
  if(/^(你好呀?|您好|嗨|哈喽|在吗|hi|hello)[！!？?。\s]*$/i.test(text.trim()))return basic('你好，我是桐木。可以帮你检查会议纪要和测试记录。')
  return basic('这台设备还没有启用本地聊天。点「…」可以直接使用技能。')
 }
 if(text.length>(jpeg?1400:650))return basic('这段话有点长，请分段发给我。')
 // Only explicitly attached images reach this process, via stdin, never a path or log.
 const cache=join(homedir(),'Library/Caches/local.tongmu.mini','gemma4-e2b')
 let stage='启动'
 try{
  await mkdir(cache,{recursive:true})
  const raw=await new Promise((resolve,reject)=>{
   const proc=execFile(helper,jpeg?[model,cache,"vision"]:[model,cache],{signal,timeout:19000,maxBuffer:512*1024},(e,out,err)=>{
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
