import {setupLive} from './live.mjs'
import {scenes,review,summary,example,localDay,quickTask} from './review.mjs'
import {readDocument,wordFile} from './documents.mjs'
const $=selector=>document.querySelector(selector)
const esc=value=>String(value??'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;')
const api=window.desktop
const {state,version,updates,recovered,readOnly}=await api.load()
const docs=new Map()
const area=$('#content')
const modal=$('dialog')
let page='review',active,draftId,revised=false,busy=false,newVersion,toastTimer,saveTimer
let writing=Promise.resolve()
function toast(message,ms=3000){
  clearTimeout(toastTimer)
  $('#message').textContent=message
  $('#message').hidden=!message
  if(ms)toastTimer=setTimeout(()=>$('#message').hidden=true,ms)
}
const removed=[]
let expiry
function showUndo(){
  if(!removed.length){$('#undo').hidden=true;return}
  clearTimeout(expiry)
  $('#undo').hidden=false
  $('#undoText').textContent=removed.at(-1).list===state.tasks?'已移除待办':'已移除草稿'
  expiry=setTimeout(()=>{removed.length=0;$('#undo').hidden=true},30000)
}
function remove(list,index){
  const [item]=list.splice(index,1)
  removed.push({list,item,index})
  modal.close()
  save();render();showUndo()
}
function undo(){
  if(!removed.length)return
  const {list,item,index}=removed.pop()
  if(list===state.tasks && list.some(t=>sameTask(t,item)))toast('待办已重新加入，保留当前内容')
  else list.splice(index,0,item)
  showUndo()
  save()
  if(page!=='drafts'||!draftId)render()
}
function sameTask(a,b){
  return (a.project||'')===(b.project||'') && a.title===b.title && a.owner===b.owner &&
    a.due===b.due && (a.time||'')===(b.time||'')
}
export function save(){
  clearTimeout(saveTimer)
  writing=writing.then(()=>api.save(state)).then(()=>true).catch(()=>{
    toast('本地保存失败，请先导出草稿再退出。',0)
    return false
  })
  return writing
}
function dialog(html){
  $('#detail').innerHTML=html
  modal.showModal()
}
function render(){
  const count=state.tasks.filter(t=>!t.done).length
  $('#count').textContent=count||''
  for(const button of document.querySelectorAll('nav button'))button.classList.toggle('active',button.dataset.page===page)
  $('h1').textContent={review:'核对材料',tasks:'待办',drafts:'草稿'}[page]
  $('#recent').innerHTML=docs.size?'<p>本次打开</p>'+[...docs].reverse().map(([id,doc])=>
    `<button data-doc="${id}" class="${page==='review'&&active===id?'active':''}" title="${esc(doc.name)}">${esc(doc.name)}</button>`).join(''):''
  area.innerHTML='<div class="wrap">'+(page==='tasks'?tasksView():page==='drafts'?draftsView():docs.has(active)?reportView(docs.get(active)):home())+'</div>'
}
function go(target,id){
  page=target
  if(target==='review'&&id)active=id
  if(target==='drafts')draftId=id
  render()
  area.scrollTop=0
}
function home(){
  const demo=review({text:example(revised)})
  return `<section class="hero">
    <svg viewBox="0 0 36 36"><path d="M17 30H8a3 3 0 0 1-3-3V6a3 3 0 0 1 3-3h12l7 7v4M19 3v8h8M10 14h7M10 19h4"/><circle cx="23" cy="23" r="7"/><path d="M28 28l5 5m-13-10 2 2 4-4"/></svg>
    <h2>拖入材料，看看哪里还要补</h2>
    <p>也可以按 Ctrl + V 粘贴截图、正文或会议纪要</p>
    <small>Word · PDF · 文本 · 图片　仅在本机处理</small>
  </section>
  <section class="sample card">
    <div class="row"><h3 class="grow">示例 · 温度记录仪测试</h3>
      <div class="switch"><button id="before" aria-pressed="${!revised}">原稿</button><button id="after" aria-pressed="${revised}">修改稿</button></div>
    </div><hr>
    ${[5,6].map(n=>{
      const issue=demo.issues.find(i=>i.line===n)
      return `<div class="item"><span class="mark ${issue?'warn':'good'}">${issue?'!':'✓'}</span>
        <div class="grow">${demo.lines[n-1]}${issue?'<p class="warn">'+issue.message+'</p>':''}</div><small>第 ${n} 行</small></div>`
    }).join('')}
    <details><summary>${demo.issues.length?'2 项待核对':'已核对 6 项'} · 查看全文</summary><pre>${demo.lines.join('\n')}</pre></details>
  </section>`
}
function reportView(doc){
  const r=doc.result
  const fields=`<select aria-label="核对标准" id="scene"><option value="">自动识别</option>${scenes.map(s=>`<option value="${s.id}" ${s.id===r.scene?.id?'selected':''}>${s.name}</option>`).join('')}</select>`
  return `<div class="row spaced"><div class="grow"><h2>${esc(doc.name)}</h2>
    <p>${r.ambiguous?'项目标识不唯一，未归档':esc(r.project)||'仅本次核对'}${doc.id&&!doc.error?' · 保存原件后自动复查':''}</p></div>
    <button id="forget" class="link">移除</button></div>
    ${doc.error?`<p class="warn">${esc(doc.error)} · 下方为上次结果</p>`:''}
    <div class="row spaced">${fields}
      ${doc.partial?'<button id="whole">按完整文档查漏</button>':''}
      ${r.checked?'<button id="copy">复制清单</button>':''}
    </div>
    ${!r.checked?`<p>${r.scene?'没找到能核对的字段，请确认原文格式。':'选择一个核对标准即可查漏，无需先建项目。'}</p>`:`
      <div class="card"><h3 class="${r.issues.length?'warn':'good'}">${esc(summary(r).split('\n')[0])}</h3>
        ${r.issues.map(i=>`<hr><div class="row"><strong>${esc(i.field)}</strong><span>${esc(i.message)}</span></div>
          ${i.line?`<details><summary>第 ${i.line} 行 · ${esc(r.lines[i.line-1].slice(0,92))}</summary>
            <pre>${esc(r.lines.slice(Math.max(0,i.line-2),i.line+1).join('\n'))}</pre></details>`:''}`).join('')}
        ${!r.issues.length?'<p>请对照原件确认实际结果和专业结论。</p>':''}
      </div>`}
    ${r.tasks.length?`<div class="row spaced"><h3 class="grow">提取到 ${r.tasks.length} 条待办</h3>
      <button id="keep" ${doc.error?'disabled':''}>加入待办</button></div>
      ${r.tasks.map(t=>`<p>${esc([t.title,t.owner,t.due,t.time].filter(Boolean).join(' · '))}</p>`).join('')}`:''}
    ${r.scene?.id==='plan'&&!doc.error?'<div class="spaced"><button class="primary" id="draft">带入草稿</button></div>':''}
    <details class="spaced"><summary>查看提取的原文</summary><pre>${esc(doc.text)}</pre></details>`
}

function tasksView(){
  const items=state.tasks.map((task,i)=>({...task,i})).sort((a,b)=>Number(a.done)-Number(b.done)||(a.due||'9999').localeCompare(b.due||'9999'))
  return `<div class="row spaced"><p class="grow">桐木运行时会在到期当天提醒你</p><button id="newTask">新建待办</button></div>`+(items.length?
    items.map(t=>`<div class="row task"><input type="checkbox" aria-label="完成待办" data-check="${t.i}" ${t.done?'checked':''}>
      <div class="grow"><div class="${t.done?'done':''}">${esc(t.title)}</div><small class="${!t.done&&t.due&&t.due<=localDay()?'warn':''}">${esc([t.project,t.owner,t.due||'未设提醒',t.time].filter(Boolean).join(' · '))}</small></div>
      <button class="link" data-edit="${t.i}">编辑</button></div>`).join(''):
    '<div class="hero"><h2>还没有待办</h2><p>拖入会议纪要，自动提取事项、负责人和截止日期。</p></div>')
}
function editTask(index){
  const t=state.tasks[index]||{}
  dialog(`<h2>${t.title?'编辑待办':'新建待办'}</h2>
    <label>事项<input id="title" maxlength="500" placeholder="明天下午3点提醒我复核报告" value="${esc(t.title)}" autofocus></label>
    <details id="schedule" ${t.title?'open':''}>
      <summary id="preview">添加提醒或负责人</summary>
      <label>负责人<input id="owner" value="${esc(t.owner)}"></label>
      <label>提醒日期<input id="due" type="date" value="${esc(t.due)}"></label>
      <label>时间<input id="time" type="time" value="${esc(t.time)}"></label>
    </details>
    <button id="saveTask" class="primary">保存</button> ${t.title?'<button id="removeTask">移除</button>':''}`)
  const titleField=$('#title')
  const edited=new Set()
  let parsed
  function showPreview(){
    const values=[$('#owner').value,$('#due').value,$('#time').value].filter(Boolean)
    $('#preview').textContent=values.length?values.join(' · '):'添加提醒或负责人'
  }
  for(const field of ['owner','due','time']){
    $('#'+field).oninput=()=>{
      edited.add(field)
      if(field==='time' && $('#time').value && !$('#due').value){
        const now=new Date()
        if($('#time').value<=now.toTimeString().slice(0,5))now.setDate(now.getDate()+1)
        $('#due').value=localDay(now)
        edited.add('due')
      }
      if(field==='due'&&!$('#due').value){$('#time').value='';edited.add('time')}
      showPreview()
    }
  }
  if(!t.title)titleField.oninput=()=>{
    parsed=quickTask(titleField.value)
    for(const field of ['owner','due','time'])if(!edited.has(field))$('#'+field).value=parsed[field]
    showPreview()
  }
  showPreview()
  titleField.onkeydown=event=>{
    if(event.key==='Enter'&&!event.isComposing){event.preventDefault();$('#saveTask').click()}
  }
  $('#saveTask').onclick=()=>{
    const title=parsed?.title||titleField.value.trim()
    if(!title)return titleField.focus()
    const due=$('#due').value
    const time=due?$('#time').value:''
    state.tasks[index]={...t,title,due,time,owner:$('#owner').value.trim(),done:!!t.done,notified:due===t.due&&time===(t.time||'')?t.notified:false}
    save();modal.close();render();remind()
  }
  if(t.title)$('#removeTask').onclick=()=>remove(state.tasks,index)
}
function keep(doc){
  const {project,tasks}=doc.result
  let added=0
  for(const t of tasks){
    if(state.tasks.some(old=>sameTask(old,{...t,project})))continue
    state.tasks.push({...t,project,done:false})
    added++
  }
  save()
  go('tasks')
  toast(added?'已加入 '+added+' 条待办':'这些待办都已记下')
  remind()
}
async function remind(){
  const now=new Date()
  const today=localDay(now)
  const time=now.toTimeString().slice(0,5)
  const due=state.tasks.filter(t=>t.due && !t.done && !t.notified &&
    (t.due<today || (t.due===today && (!t.time||t.time<=time))))
  if(!due.length)return
  const message=due.length===1?due[0].title:due.length+' 条待办已到期'
  if(await api.notify(message)){
    for(const t of due)t.notified=true
    save()
  }
}
function createDraft(result){
  const title=result?.project || result?.values.方法名称 || '方法开发计划书'
  const lines=scenes.find(s=>s.id==='plan').fields.map(f=>f+'：'+(result?.values[f]||''))
  const text=[title,'',...lines].join('\n')
  state.drafts.unshift({title,text,id:crypto.randomUUID(),date:localDay()})
  save()
  go('drafts',state.drafts[0].id)
  const pos=text.indexOf('：\n')
  $('#editor').focus()
  $('#editor').setSelectionRange(pos===-1?text.length:pos+1,pos===-1?text.length:pos+1)
}
function draftsView(){
  const draft=state.drafts.find(d=>d.id===draftId)
  if(draft)return `<div class="row spaced"><button class="link" id="back">全部草稿</button><small class="grow" id="saved">本机自动保存</small>
    <button id="export" class="primary">导出 Word</button></div><textarea aria-label="计划书正文" id="editor">${esc(draft.text)}</textarea>`
  return `<div class="row spaced"><p class="grow">打开计划书可直接带入已有内容</p><button id="draft">新建计划书</button></div>`+
    state.drafts.map((d,i)=>`<div class="row task"><div class="grow"><h3>${esc(d.title)}</h3><small>${esc(d.date)}</small></div><button data-draft="${i}">继续写</button><button data-remove="${i}" class="link">移除</button></div>`).join('')
}
function inspect(doc){
  doc.result=review({...doc,title:doc.name})
}
export async function ingest(input,refresh=false){
  if(!input)return
  const {name,id}=input
  if(refresh && !docs.has(id))return
  try{
    if(input.error)throw Error(input.error)
    const text=(input.text??await readDocument(name,input.bytes)).trim()
    if(!text||text.length>500000||text.includes('\0'))throw Error('请提供有可读文字且不超过 50 万字的材料')
    const key=id||crypto.randomUUID()
    if(refresh && !docs.has(key))return
    const old=docs.get(key)
    const doc={text,name,id,now:old?.now||new Date(),partial:input.partial??(/\.(png|jpe?g|webp)$/i.test(name)||!id)}
    inspect(doc)
    if(old?.scene && old.result.project===doc.result.project){
      doc.scene=old.scene
      doc.partial=old.partial
      inspect(doc)
    }
    docs.set(key,doc)
    if(!refresh)go('review',key)
    else if(page==='review'&&active===key){
      render()
      toast('已按最新原件复查')
    }
  }catch(error){
    if(refresh||docs.has(id)){
      if(!refresh)go('review',id)
      const doc=docs.get(id)
      if(!doc||doc.error)return
      doc.error=error.message
      if(page==='review'&&active===id)render()
    }else{
      if(id)await api.forget(id)
      throw error
    }
  }
}
async function openBatch(files){
  if(busy){toast('正在核对，请稍后再打开');return}
  busy=true
  try{
    if(files&&files.length>20)throw Error('每次最多打开 20 份材料')
    const entries=files||await api.open()
    const errors=[]
    for(const file of entries){
      toast('正在本机核对…',0)
      try{
        let input
        if(typeof file==='string')input=await api.read(file)
        else if(file instanceof File){
          if(file.size>32*1024*1024)throw Error('文件超过 32 MB')
          input=await api.drop(file) || {name:file.name,bytes:new Uint8Array(await file.arrayBuffer())}
        }else input=file
        await ingest(input)
      }catch(error){errors.push(error.message)}
    }
    toast(errors.length?errors.length+' 份未能打开 · '+errors[0]:'',7000)
  }catch(error){toast(error.message)}
  finally{busy=false}
}
async function recheck(){
  if(busy)return
  busy=true
  try{
    for(const doc of docs.values())if(doc.id)await ingest(await api.read(doc.id),true)
  }finally{busy=false}
}
let updating=false
api.onProgress(percent=>{
  if(updating)$('#update').textContent='正在下载 · '+percent+'%'
})
async function check(manual=false){
  if(!updates||updating||(!manual&&!state.automatic))return
  const button=$('#update')
  button.disabled=true
  try{
    const result=await api.check()
    if(updating)return
    newVersion=result
    button.textContent=newVersion?'有更新 · '+newVersion.version:'检查更新'
    button.classList.toggle('ready',!!newVersion)
    if(manual && !newVersion)toast('已是最新版本')
    if(manual && newVersion)offer()
  }catch{if(manual)toast('无法验证更新，请稍后重试')}
  finally{button.disabled=updating}
}
function offer(){
  const selected=newVersion
  dialog(`<h2>更新桐木</h2><p>${esc(selected.version)} · ${selected.build}</p><p>${esc(selected.notes)}</p>
    <p>草稿和待办将保留。本次打开的材料在重启后需要重新打开。</p>
    <button class="primary" id="install">更新并重启</button>`)
  $('#install').onclick=async event=>{
    event.target.disabled=true
    modal.close()
    const button=$('#update')
    updating=true
    button.disabled=true
    try{
      if(!await save())return
      button.textContent='正在下载…'
      if(await api.install(selected.offer)==='changed'){
        newVersion=null
        button.classList.remove('ready')
        toast('更新内容有变，请重新确认。')
      }else toast('已验证安装包，正在重启…',0)
    }catch{toast('更新未完成，已保留当前版本。请稍后重试。')}
    finally{
      updating=false
      button.disabled=false
      button.textContent=newVersion?'有更新 · '+newVersion.version:'检查更新'
    }
    if(!newVersion)await check(true)
  }
}
const actions={
  before:()=>{revised=false;render();$('#before').focus()},
  after:()=>{revised=true;render();$('#after').focus()},
  open:()=>openBatch(),
  paste:async()=>openBatch([await api.paste()]),
  whole:()=>{const doc=docs.get(active);doc.partial=false;inspect(doc);render()},
  copy:async()=>{await api.copy(summary(docs.get(active).result));toast('已复制核对清单')},
  forget:()=>{
    api.forget(active)
    docs.delete(active)
    active=[...docs.keys()].at(-1)
    render()
  },
  keep:()=>keep(docs.get(active)),
  restore:undo,
  newTask:()=>editTask(state.tasks.length),
  draft:()=>createDraft(page==='review'?docs.get(active)?.result:null),
  back:()=>go('drafts'),
  export:async()=>{if(await api.export(wordFile($('#editor').value)))toast('已导出 Word 文档')},
  update:()=>newVersion?offer():check(true),
  preferences:()=>{
    dialog(`<h2>桐木</h2><p>桌面试用版 ${esc(version)}</p><p>材料只在本机核对。退出后不保留打开的原文，已保存的草稿和待办留在本机。</p>
      ${updates?`<label><input type="checkbox" id="automatic" ${state.automatic?'checked':''}> 自动检查更新</label>`:''}`)
    if(updates)$('#automatic').onchange=event=>{state.automatic=event.target.checked;save();check()}
  }
}
document.addEventListener('click',async event=>{
  const button=event.target.closest('button')
  if(!button)return
  const data=button.dataset
  try{
    if(data.page)go(data.page)
    if(data.doc)go('review',data.doc)
    if(data.edit)editTask(Number(data.edit))
    if(data.draft)go('drafts',state.drafts[data.draft].id)
    if(data.remove){
      dialog('<h3>移除这份草稿？</h3><p>已导出的文件会保留。</p><button id="confirm">移除草稿</button>')
      $('#confirm').onclick=()=>remove(state.drafts,Number(data.remove))
    }
    if(Object.hasOwn(actions,button.id))await actions[button.id]()
  }catch(error){toast(error.message)}
})
document.addEventListener('change',event=>{
  const target=event.target
  if(target.id==='scene'){
    const doc=docs.get(active)
    doc.scene=target.value
    inspect(doc)
    render()
  }
  if(target.dataset.check){
    state.tasks[target.dataset.check].done=target.checked
    save();render()
  }
})
document.addEventListener('input',event=>{
  if(event.target.id!=='editor')return
  const draft=state.drafts.find(d=>d.id===draftId)
  draft.text=event.target.value
  draft.title=draft.text.split('\n')[0].slice(0,80)||'未命名计划书'
  draft.date=localDay()
  $('#saved').textContent='正在保存…'
  clearTimeout(saveTimer)
  saveTimer=setTimeout(async()=>{
    const ok=await save()
    if($('#saved'))$('#saved').textContent=ok?'已保存到本机':'保存失败'
  },220)
})
let closing=false
window.addEventListener('beforeunload',event=>{
  if(closing||readOnly)return
  event.preventDefault()
  event.returnValue=false
  save().then(ok=>{
    if(ok){closing=true;window.close()}
    else{
      modal.close()
      dialog('<h3>本地保存失败</h3><p>退出会丢失未保存的内容。可先关闭提示，导出草稿。</p><button id="quit">放弃修改并退出</button>')
      $('#quit').onclick=()=>{closing=true;window.close()}
    }
  })
})
document.addEventListener('keydown',event=>{
  if(document.body.classList.contains('watching'))return
  if(event.ctrlKey && event.key.toLowerCase()==='z' && !modal.open && !event.target.matches('textarea,input') && removed.length){
    event.preventDefault();undo()
  }
  if(event.ctrlKey&&event.key.toLowerCase()==='o'&&!modal.open){event.preventDefault();openBatch()}
})
document.addEventListener('paste',event=>{
  if(document.body.classList.contains('watching')){event.preventDefault();return}
  if(modal.open||event.target.matches('textarea,input'))return
  event.preventDefault()
  const data=event.clipboardData
  if(data.files.length)openBatch([...data.files])
  else openBatch([{name:'粘贴的文字',text:data.getData('text/plain')}])
})
document.addEventListener('dragover',event=>{
  event.preventDefault()
  if(!modal.open&&!document.body.classList.contains('watching'))$('#drop').hidden=false
})
document.addEventListener('dragleave',event=>{if(!event.relatedTarget)$('#drop').hidden=true})
document.addEventListener('drop',event=>{
  event.preventDefault()
  $('#drop').hidden=true
  if(!modal.open&&!document.body.classList.contains('watching'))openBatch([...event.dataTransfer.files])
})
setupLive(toast)
api.onTasks(()=>go('tasks'))
$('#update').hidden=!updates
render()
if(readOnly)dialog('<h2>本地记录无法读取</h2><p>已停止写入，以免破坏旧数据。此次修改不能保存，请导出后再退出。</p>')
else if(recovered)toast('已从本机副本恢复记录')
check()
remind()
setInterval(recheck,5000)
setInterval(remind,60000)
setInterval(check,3600000)
