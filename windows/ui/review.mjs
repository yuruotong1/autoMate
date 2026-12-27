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

function extract(lines){
  const pairs=new Map(),rows=[]
  let header
  function add(field,value,line){
    if(!known.has(field))return
    if(!pairs.has(field))pairs.set(field,[])
    pairs.get(field).push({line,value:clean(value)})
  }
  for(const [index,text] of lines.entries()){
    const line=index+1
    if(/^\s*\|?[\s|:-]*---[\s|:-]*$/.test(text))continue
    if(text.includes('\t')||text.includes('|')){
      const cells=text.replace(/^\||\|\s*$/g,'').split(/[\t|]/).map(clean)
      if(cells.includes('待办事项') && cells.filter(x=>taskFields.includes(x)).length>=2){
        header=cells
        continue
      }
      if(header && cells.length===header.length && !known.has(cells[0])){
        const row={line}
        for(const field of taskFields)row[field]=cells[header.indexOf(field)] || ''
        rows.push(row)
        continue
      }
      header=null
      if(known.has(cells[0])) {
        for(let i=0;i<cells.length;i+=2)add(cells[i],cells[i+1]||'',line)
        continue
      }
    }else header=null
    const field=/^([^:：]{1,24})[:：]\s*(.*)$/.exec(clean(text))
    if(field)add(clean(field[1]),field[2],line)
  }
  if(!rows.length && pairs.has('待办事项')){
    const count=pairs.get('待办事项').length
    for(let i=0;i<count;i++){
      const row={line:pairs.get('待办事项')[i].line}
      for(const field of taskFields){
        const all=pairs.get(field)||[]
        row[field]=all.length===count ? all[i].value:''
      }
      rows.push(row)
    }
  }
  return {pairs,rows}
}

export function review({text,title='',scene='',partial=false,now=new Date()}){
  const lines=text.replace(/\r\n?/g,'\n').split('\n')
  const {pairs,rows}=extract(lines)
  const head=title+'\n'+lines.slice(0,5).join('\n')
  const ranked=scenes.map(item=>{
    const matches=item.fields.filter(x=>pairs.has(x)).length
    const named=item.keywords.some(word=>head.includes(word))
    return {item,score:(named?6:0)+(matches>=2?matches*2:0)+(item.id==='meeting' && rows.length?6:0)}
  }).sort((a,b)=>b.score-a.score)
  const selected=scenes.find(s=>s.id===scene) || (ranked[0].score>ranked[1].score ? ranked[0].item:null)
  const identifier=field=>pairs.get(field)?.[0].value || ''
  const code=identifier('项目编号'),name=identifier('项目名称')
  const ambiguous=['项目名称','项目编号'].some(k=>pairs.get(k)?.length>1)
  const project=ambiguous?'':[code,name].filter(v=>!missing(v)).join(' · ')
  const issues=[],values={},tasks=[]
  let checked=0
  for(const field of selected?.fields||[]){
    if(rows.length && selected.id==='meeting' && taskFields.includes(field))continue
    const found=pairs.get(field)||[]
    if(partial && !found.length)continue
    checked++
    const {value,line}=found[0]||{}
    let message=''
    if(!found.length)message='没有找到这一项，请核对原件'
    else if(found.length>1)message='同一项出现多次，请逐项核对'
    else if(missing(value))message='请补充这一项'
    else if(field==='实际结果' && /^(正常|通过|符合|合格|pass|成功|符合预期)[。.!！]?$/i.test(value))
      message='请写出实际观测值，单写结论无法核对'
    if(message)issues.push({field,message,line})
    else values[field]=value
  }
  if(selected?.id==='meeting')for(const row of rows){
    checked+=3
    const due=dateOf(row.截止日期,now)
    for(const field of taskFields){
      if(missing(row[field]) || (field==='截止日期'&&!due))
        issues.push({field,line:row.line,message:field==='截止日期'?'请确认具体年月日':'请补充这一项'})
    }
    if(!missing(row.待办事项))tasks.push({title:row.待办事项,owner:missing(row.负责人)?'':row.负责人,due})
  }
  return {scene:selected,issues,checked,values,project,ambiguous,tasks,lines,partial}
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
