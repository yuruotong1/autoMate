import {review,scenes} from './review.mjs'

export function sensitive(text){
  return /登录|密码|口令|验证码|解锁|password|signin|login|passcode|两步验证|二次验证|私钥|密钥|2fa/i.test(text.normalize('NFKC').replace(/\s/g,''))
}

function predict(model,lines,index,scene){
  const line=lines[index]
  if(new RegExp(model.skip).test(line.trim()))return
  const text=line.normalize('NFKC').replace(/[^\u3400-\u9fff0-9]/g,'')
  if(text.length>180)return
  const seen=new Set(),scores=model.classes.map(()=>0)
  for(let i=0;i<text.length;i++)for(let size=2;size<=3&&i+size<=text.length;size++){
    const token=text.slice(i,i+size),weights=model.weights[token]
    if(!weights||seen.has(token))continue
    seen.add(token)
    weights.forEach((n,k)=>scores[k]+=n)
  }
  if(seen.size<2)return
  const best=Math.max(...scores),k=scores.indexOf(best),norm=Math.sqrt(seen.size)
  const label=model.classes[k]
  if(!k || (scene && label.scene!==scene) || best<model.threshold*norm ||
     best-Math.max(...scores.filter((_,i)=>i!==k))<model.margin*norm)return
  const context=lines.slice(Math.max(0,index-2),index+3).map(s=>s.normalize('NFKC').replace(/\s/g,''))
  if(context.some(s=>new RegExp(label.nearby).test(s)))return
  if(new RegExp(label.require).test(text)&&!new RegExp(label.exclude).test(text))
    return {field:label.field,message:label.hint,scene:label.scene}
}

// Never treat an off-screen field as missing. Use at most one grounded suggestion.
export function advice(model,text,scene=''){
  if(sensitive(text)||/仅供参考|历史样例|填表说明|模板|示例|范本|样例/.test(text))return
  const lines=text.split(/\r?\n/).slice(0,120).map(s=>s.replace(/(?<=[\u3400-\u9fff]) +(?=[\u3400-\u9fff：:])/g,''))
  const result=review({text:lines.join('\n'),scene,screen:true})
  const issue=result.issues.find(i=>i.line && lines[i.line-1]?.includes(i.field))
  if(issue){
    const message=issue.empty?model.prompts[issue.field]||issue.message:issue.message
    return {...issue,message,scene:result.scene.id,excerpt:lines[issue.line-1].trim()}
  }
  for(const i of lines.keys()){
    const hint=predict(model,lines,i,scene||result.scene?.id)
    if(hint)return {...hint,line:i+1,excerpt:lines[i].trim()}
  }
}

export function sceneName(id){return scenes.find(s=>s.id===id)?.name}
