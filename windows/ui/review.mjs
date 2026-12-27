import {DEFAULTS} from '../generated/scenes.mjs'

export const scenes=DEFAULTS.map((item,i)=>({
  id:['test','meeting'][i],name:item.name,keywords:item.keys.split('，'),
  fields:item.steps.flatMap(step=>step.fields.split('，').filter(Boolean))
}))
scenes.push({id:'plan',name:'方法开发计划书',keywords:['方法开发计划书','扩项材料','非标扩项'],
  fields:['方法名称','需求与缺口','适用范围','技术依据','检测参数','判定与记录','样品与环境','验证设计','证据与交付']})

const known=new Set(['项目名称','项目编号',...scenes.flatMap(scene=>scene.fields)])
const taskFields=['待办事项','负责人','截止日期']
const clean=value=>value.replace(/^[\s#*•-]+|[\s*]+$/g,'')
const missing=value=>!value || /^(?:待(?:补充|补|填|定|确认|完善)|暂无|无|空|TBD|N\/A|[.。—_-]+)$/i.test(value.trim())
export function localDay(date=new Date()){
  return [date.getFullYear(),date.getMonth()+1,date.getDate()].map(n=>String(n).padStart(2,'0')).join('-')
}
export function dateOf(value,now=new Date()){
  const relative=['今天','明天','后天'].indexOf(value)
  if(relative>=0) return localDay(new Date(now.getFullYear(),now.getMonth(),now.getDate()+relative))
  const match=/^(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})日?$/.exec(value)
  if(!match)return ''
  const [,y,m,d]=match.map(Number),date=new Date(y,m-1,d)
  return date.getFullYear()===y && date.getMonth()===m-1 && date.getDate()===d ? localDay(date):''
}

// Only consume a leading, unambiguous date. "整理明天的报告" is a title,
// and a malformed time must never become a midnight notification.
export function quickTask(raw,now=new Date()){
  const text=raw.trim()
  const fallback={title:text,owner:'',due:'',time:''}
  const match=/^(今天|明天|后天|\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}日?)\s*(.*)$/u.exec(text)
  let title=text,due='',time=''
  if(match){
    due=dateOf(match[1],now)
    title=match[2]
    if(!due||/^(?:的|以前|之前|或|和|还是|到|不要|不用|取消|之后|至|[至~—-])/.test(title))return fallback
    const namedHour=/^(凌晨|早上|上午|中午|下午|晚上)?(十一|十二|十|[一二两三四五六七八九])(?=[点时])/
    title=title.replace(namedHour,(_,period,hour)=>(period||'')+['','一','二','三','四','五','六','七','八','九','十','十一','十二'].indexOf(hour==='两'?'二':hour))
    const clock=/^(凌晨|早上|上午|中午|下午|晚上)?\s*(\d{1,2})(?:[：:](\d{2})|[点时](?:(半)|(\d{1,2})分?)?)\s*/.exec(title)
    if(clock){
      let hour=Number(clock[2])
      const minute=clock[4]?30:Number(clock[3]||clock[5]||0)
      if(minute>59 || hour>23 || (clock[1] && (hour<1||hour>12)))return fallback
      if(clock[1]==='中午' && ![11,12,1,2].includes(hour))return fallback
      if(['下午','晚上'].includes(clock[1]) && hour<12 || clock[1]==='中午' && hour<=2)hour+=12
      if(['凌晨','晚上'].includes(clock[1]) && hour===12)return fallback
      title=title.slice(clock[0].length)
      if(/^[\d:：点时至~—-]/.test(title))return fallback
      time=String(hour).padStart(2,'0')+':'+String(minute).padStart(2,'0')
    }else if(/^(?:凌晨|早上|上午|中午|下午|晚上|\d)/.test(title))return fallback
    title=title.replace(/^[，, ]*(?:提醒我)?\s*/,'')
    if(/今天|明天|后天|取消|不用|不要/.test(title))return fallback
  }
  const assignment=/^([\p{L}·]{1,10})负责(.+)$/u.exec(title)
  const owner=assignment?.[1]||''
  if(assignment)title=assignment[2].trim()
  return title?{title,owner,due,time}:fallback
}

const planFields=new Set(scenes.find(s=>s.id==='plan').fields)
const outline=/^(?:[（(][一二三四五六七八九十\d]+[)）]|[一二三四五六七八九十]+[、.．]|\d{1,3}(?:[.．]\d{1,3}){0,4}(?:[、)）]|[.．](?!\d)|\s+))\s*/
function label(raw){
  const name=clean(raw).replace(outline,'').replace(/[：:]$/,'').replace(/\s/g,'')
  return known.has(name)?name:''
}

// Only suggest explicit assignments or unchecked boxes. Quoted and completed
// actions stay in the source and are never turned into reminders.
function note(text,line){
  const item=text.trim().replace(/^[-*•]\s*/,'')
  if(item.length>320 || /^(?:\[[xX✓]\]|>|已完成|取消)/.test(item))return
  const check=/^\[ \]/.test(item)
  const body=item.replace(/^\[ \]\s*/,'')
  const match=/^([\p{L}·]{1,12})\s*(负责|：|:)\s*(.+)$/u.exec(body)
  if(!check&&match?.[2]!=='负责')return
  let title=match?.[3]||body
  if(/^(?:不用|无需|不再|取消|已完成)/.test(title))return
  const date=/(今天|明天|后天|\d{4}[-/.年]\d{1,2}[-/.月]\d{1,2}日?)(?:\s+(\d{1,2}:\d{2}))?(?:前完成|之前|前)?/g
  const dates=[...title.matchAll(date)]
  if(dates.length>1)return
  const when=dates[0]
  if(when)title=title.replace(when[0],'').replace(/^[，, ]+|[，, 。]+$/g,'')
  if(!title)return
  return {line,待办事项:title,负责人:match?.[1]||'',截止日期:when?[when[1],when[2]].filter(Boolean).join(' '):''}
}

function extract(lines,sections){
  const pairs=new Map(),rows=[],notes=[],groups=[]
  let header,group={},heading,body=[],problem
  function add(field,value,line){
    if(!field)return
    if(!pairs.has(field))pairs.set(field,[])
    const entry={line,value:clean(value)}
    pairs.get(field).push(entry)
    if(!taskFields.includes(field))return
    if(field in group){
      if(!group.待办事项)problem=line
      groups.push(group)
      group={}
    }
    group[field]=entry
  }
  function flush(){
    if(heading)add(heading.field,body.join('\n'),body.length?heading.start:heading.line)
    heading=null
    body=[]
  }
  for(const [index,text] of lines.entries()){
    const line=index+1
    const raw=clean(text)
    if(!raw){if(body.length)flush();continue}
    if(text.includes('\t')||text.trimStart().startsWith('|')){
      flush()
      const cells=(text.includes('\t')?text.split('\t'):text.trim().replace(/^\||\|$/g,'').split('|')).map(clean)
      if(cells.every(c=>/^[:\s-]*$/.test(c)))continue
      if(cells.includes('待办事项') && cells.filter(x=>taskFields.includes(x)).length>=2){
        header=cells
        if(taskFields.some(k=>cells.filter(c=>c===k).length>1))problem=line
        continue
      }
      if(header){
        if(cells.length!==header.length){problem=line;continue}
        const row={line}
        for(const field of taskFields)row[field]=cells[header.indexOf(field)] || ''
        rows.push(row)
        continue
      }
      const keys=cells.filter((_,i)=>i%2===0).map(label)
      if(cells.length%2===0 && keys.every(Boolean) && !cells.every(c=>label(c)))
        keys.forEach((key,i)=>add(key,cells[i*2+1],line))
      continue
    }
    header=null
    const match=/^([^:：]{1,40})[:：]\s*(.*)$/.exec(raw)
    const field=label(match?.[1]||raw)
    if(field){
      flush()
      if(sections && planFields.has(field) && !match?.[2])heading={field,line}
      else if(match)add(field,match[2],line)
    }else if(heading){
      if((outline.test(raw)&&!/^\d+(?:\.\d+)?\s/.test(raw))||/^#{1,6}\s/.test(text.trim())||match){flush();continue}
      if(!body.length)heading.start=line
      body.push(text.trim())
    }else{
      const action=note(text,line)
      if(action)notes.push(action)
    }
  }
  flush()
  if(Object.keys(group).length)groups.push(group)
  if(!rows.length && pairs.has('待办事项')){
    for(const block of groups){
      if(!block.待办事项){problem=Object.values(block)[0].line;continue}
      const row={line:block.待办事项.line}
      for(const field of taskFields)row[field]=block[field]?.value||''
      rows.push(row)
    }
  }
  const ordinary=!rows.length && notes.length>0 && !problem
  return {pairs,rows:problem?[]:ordinary?notes:rows,ordinary,problem}
}
export function review({text,title='',scene='',partial=false,screen=false,now=new Date()}){
  partial ||= screen
  const lines=text.replace(/\r\n?/g,'\n').split('\n')
  const {pairs,rows,problem,ordinary}=extract(lines,!screen&&(!partial || !/\.(png|jpg|jpeg|webp)$/i.test(title)))
  const head=title+'\n'+lines.slice(0,5).join('\n')
  const ranked=scenes.map(item=>{
    const matches=item.fields.filter(x=>pairs.has(x)).length
    const named=item.keywords.some(word=>head.includes(word))
    return {item,score:(named?6:0)+(matches>=2?matches*2:0)+(item.id==='meeting' && (rows.length||problem)?6:0)}
  }).sort((a,b)=>b.score-a.score)
  const selected=scenes.find(s=>s.id===scene) || (ranked[0].score>ranked[1].score ? ranked[0].item:null)
  const identifier=field=>pairs.get(field)?.[0].value || ''
  const code=identifier('项目编号'),name=identifier('项目名称')
  const ambiguous=['项目名称','项目编号'].some(k=>pairs.get(k)?.length>1)
  const project=ambiguous?'':[code,name].filter(v=>!missing(v)).join(' · ')
  const issues=[],values={},tasks=[]
  let checked=0
  if(!screen && problem && selected?.id==='meeting'){
    checked++
    issues.push({field:'待办事项',line:problem,message:'表头或行列不一致，请核对原件，未自动分配待办'})
  }
  for(const field of selected?.fields||[]){
    if(!screen && selected.id==='meeting' && (ordinary||((rows.length||problem)&&taskFields.includes(field))))continue
    const found=pairs.get(field)||[]
    if(partial && !found.length)continue
    checked++
    // OCR may show several tasks or just a fragment. Check the visible
    // label itself, without guessing which row owns the field.
    if(screen && selected.id==='meeting' && taskFields.includes(field)){
      const empty=found.find(entry=>missing(entry.value))
      if(empty)issues.push({field,line:empty.line,empty:true,message:'请补充这一项'})
      continue
    }
    const {value,line}=found[0]||{}
    let message=''
    if(!found.length)message='没有找到这一项，请核对原件'
    else if(found.length>1)message='同一项出现多次，请逐项核对'
    else if(missing(value))message='请补充这一项'
    else if(field==='实际结果' && /^(正常|通过|符合|合格|pass|成功|符合预期)[。.!！]?$/i.test(value))
      message='请写出实际观测值，单写结论无法核对'
    if(message)issues.push({field,message,line,...(screen&&found.length===1&&missing(value)?{empty:true}:{})})
    else values[field]=value
  }
  if(!screen&&selected?.id==='meeting')for(const row of rows){
    checked+=3
    const [day,clock,...extra]=row.截止日期.trim().split(/\s+/)
    const time=clock && /^(?:[01]?\d|2[0-3]):[0-5]\d$/.test(clock) ? clock.padStart(5,'0'):''
    const due=extra.length || (clock&&!time)?'':dateOf(day,now)
    for(const field of taskFields){
      if(missing(row[field]) || (field==='截止日期'&&!due))
        issues.push({field,line:row.line,message:field==='截止日期'?'请确认具体年月日':'请补充这一项'})
    }
    if(!missing(row.待办事项))tasks.push({title:row.待办事项,owner:missing(row.负责人)?'':row.负责人,due,...(due&&time?{time}:{})})
  }
  return {scene:selected,issues,checked,values,project,ambiguous,tasks,lines,partial,ordinary}
}

export function summary(result){
  const {scene,checked,partial,issues}=result
  return [scene.name+' · '+(partial?'可见范围':'已核对')+' '+checked+' 项 · '+
    (issues.length?issues.length+' 项待核对':'未发现规则内问题'),
    ...issues.map(i=>'• '+i.field+(i.line?'（第 '+i.line+' 行）':'')+'：'+i.message)].join('\n')
}

export const example=revised=>['产品名称：温度记录仪','软件版本：v2.1','测试环境：室温 23 ℃',
  '预期结果：偏差小于 1 ℃',revised?'实际结果：测得偏差 0.2 ℃':'实际结果：通过',
  revised?'证据编号：E-017':'证据编号：待补充'].join('\n')
