import {DEFAULTS} from '../../studio-model.mjs'
import {choose,fieldsOf} from '../../match.mjs'
import {gate} from './policy.mjs'

// Profiles describe exactly these two stock skills. Never map a new skill by position.
function same(a,b){
 return a.name===b.name && a.keys===b.keys && a.steps.length===b.steps.length &&
  a.steps.every((s,i)=>s.fields===b.steps[i].fields)
}
export async function suggest(load,flows,text,screen=false){
 const base=choose(flows,text)
 if(base.state==='paused'||base.state==='tie')return base
 const indexes=DEFAULTS.map(flow=>flows.findIndex(x=>same(x,flow)))
 if(flows.length!==DEFAULTS.length||indexes.includes(-1))return base
 const quiet={state:'none'}
 if(!screen&&/别管|不需要|先不用|不用|不要|不必|暂停|别再|别帮|还没写完/.test(text))return {state:'paused'}
 if(!screen&&base.state==='matched')return base
 // A missing row is different from a visible blank. Require multiple
 // recognized labels with real content before checking for omitted rows.
 const structured=screen&&base.state==='matched'&&hasOmittedRow(flows[base.i],text)
 if(!structured&&!gate({source:screen?'screen':'ask',text}).allowed)return quiet
 const scores=await (await load()).score(text)
 const [first,second]=scores.map((v,i)=>({i,v})).sort((a,b)=>b.v-a.v)
 if(first.i>=indexes.length||first.v<.15||first.v-second.v<.05)return quiet
 return {state:'matched',i:indexes[first.i],via:'bge'}
}

function hasOmittedRow(flow,text){
 const fields=new Set(flow.steps.flatMap(s=>fieldsOf(s.fields)))
 const populated=new Set()
 for(const line of text.normalize('NFKC').split('\n')){
  const row=line.match(/^\s*([^:]{1,16}):\s*(\S.*)$/)
  if(row&&fields.has(row[1].trim()))populated.add(row[1].trim())
 }
 return populated.size>=3 && populated.size<fields.size
}
