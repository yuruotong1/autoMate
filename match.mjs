export const fieldsOf=s=>[...new Set(String(s||'').split(/[,，、;；\n]/).map(x=>x.trim()).filter(Boolean))]
const simple=t=>t.normalize('NFKC').toLowerCase().replace(/\s/g,'')
export function choose(flows,text){
 const str=simple(text)
 if(!str||/(先别|暂不|不想|别再|不要|停止|取消|禁止|不必|无需|不用|别)(再|帮我|自动|继续|去|做|进行|给我)*(审|核|检|查|运行|执行|启动|处理|看|做|分析|操作|识别|匹配)|^(停|停下|停止|取消|算了|别动)|\b(stop|cancel|don't|do not)\b/i.test(text)||/先别|不要执行|别检查/.test(str))return {state:'paused'}
 const rank=flows.map((flow,i)=>{
   const words=[...new Set([flow.name,...fieldsOf(flow.keys)].filter(Boolean))]
   const hits=words.filter(w=>str.includes(simple(w)))
   return {i,hits}
 }).sort((a,b)=>b.hits.length-a.hits.length)
 if(!rank[0]?.hits.length)return {state:'none'}
 if(rank[0].hits.length===rank[1]?.hits.length)return {state:'tie'}
 return {state:'matched',...rank[0]}
}
export function region(rows){
 return rows.filter(x=>x.confidence>=0.4).map(x=>x.text).join('\n')
}
