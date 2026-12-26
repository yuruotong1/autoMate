import {choose,fieldsOf} from '../../match.mjs'
import {DEFAULTS} from '../../studio-model.mjs'

export function gate({source,text}){
 const base=choose(DEFAULTS,text)
 const keyword=base.i??-1
 const result={keyword,allowed:false,rule:-1}
 if(base.state==='paused'||base.state==='tie')return result
 if(source==='ask'){
   if(/不用|不要|不需要|不必|别|还没|暂缓|取消|停止|停一|如何|怎么|怎样|什么意思|模板|翻译|改写|教程/.test(text))return result
   if(!/核|查|审|看|复核|过一遍|确认|帮|漏/.test(text))return result
   return {keyword,allowed:true,rule:keyword}
 }
 if(/^(聊天|群聊|消息|浏览器搜索|视频播放|搜索结果)/.test(text.trim()))return result
 const pairs=text.normalize('NFKC').split('\n').map(row=>row.match(/^\s*([^:\n]{1,16}?)\s*:\s*(.*)$/)).filter(Boolean)
 if(pairs.length<2 || !pairs.some(([,k,v])=>/^(|待定|待补充?|未填|待填|暂无|未提供|[_—.-]+)$/.test(v.trim())||(k==='实际结果'&&/^(通过|正常|合格|pass)$/i.test(v.trim()))))return result
 const keys=new Set(pairs.map(([,k])=>k.trim()))
 const hits=DEFAULTS.map(flow=>new Set(flow.steps.flatMap(s=>fieldsOf(s.fields)).filter(key=>keys.has(key))).size)
 const structured=hits[0]===hits[1]||Math.max(...hits)<2?-1:hits.indexOf(Math.max(...hits))
 return {keyword,allowed:true,rule:keyword>=0?keyword:structured}
}
