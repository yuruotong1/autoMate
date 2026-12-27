import {ingest,save} from './app.mjs'
import {example} from './review.mjs'
import {wordFile,readDocument} from './documents.mjs'

export async function test(){
  const click=selector=>document.querySelector(selector).click()
  const expect=text=>{if(!document.body.textContent.includes(text))throw Error('Missing '+text)}
  if(document.querySelector('#live').checkVisibility()||!document.querySelector('main').checkVisibility())
    throw Error('Unexpected follow panel on launch')
  expect('2 项待核对')
  click('#after')
  expect('已核对 6 项')
  await ingest({name:'测试记录.docx',bytes:wordFile(example(false)),id:crypto.randomUUID()})
  expect('已核对 6 项 · 2 项待核对')
  expect('第 5 行')
  await ingest({name:'会议纪要.txt',text:'会议时间：2026-08-05\n会议议题：复核\n参会人员：周、陈\n待办事项\t负责人\t截止日期\n补交报告\t陈\t2030-09-30'})
  click('#keep')
  expect('补交报告')
  expect('2030-09-30')
  await ingest({name:'计划书.md',text:'方法名称：温度记录\n适用范围：低温'})
  click('#draft')
  if(!document.querySelector('#editor').value.includes('低温'))throw Error('Missing prefill')
  if(!await save())throw Error("Cannot save workspace")
  const state=await window.desktop.load()
  if(state.state.tasks.length!==1||state.state.drafts.length!==1)throw Error('Workspace save failed')
  console.log('PASS example, Word, meeting table, tasks, draft, persistence')
  click('[data-page=tasks]')
  click('#newTask')
  const title=document.querySelector('#title')
  title.value='明天下午三点半提醒我复核报告'
  title.dispatchEvent(new Event('input',{bubbles:true}))
  expect('15:30')
  title.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}))
  expect('复核报告')
  click('[data-edit="1"]')
  click('#removeTask')
  if(document.querySelectorAll('.task').length!==1)throw Error('Remove failed')
  click('#restore')
  if(document.querySelectorAll('.task').length!==2)throw Error('Undo failed')
  console.log('PASS quick entry and undo')
  const canvas=document.createElement('canvas')
  canvas.width=640;canvas.height=130
  const ctx=canvas.getContext('2d')
  ctx.fillStyle='white';ctx.fillRect(0,0,640,130)
  ctx.fillStyle='black';ctx.font='bold 60px Arial';ctx.fillText('TEST 12345',30,80)
  const blob=await new Promise(resolve=>canvas.toBlob(resolve))
  const result=await readDocument('test.png',new Uint8Array(await blob.arrayBuffer()))
  if(!result.includes('12345'))throw Error('Offline OCR failed')
  console.log('PASS offline OCR')
  const pdf='%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'+
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'+
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>\nendobj\n'+
    '4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n'+
    '5 0 obj\n<< /Length 38 >>\nstream\nBT /F1 12 Tf 10 50 Td (Tongmu) Tj ET\nendstream\nendobj\n'
  const offsets=[...pdf.matchAll(/\d 0 obj/g)].map(m=>String(m.index).padStart(10,'0')+' 00000 n \n').join('')
  const raw=pdf+'xref\n0 6\n0000000000 65535 f \n'+offsets+'trailer\n<< /Root 1 0 R /Size 6 >>\nstartxref\n'+pdf.length+'\n%%EOF'
  if(!(await readDocument('test.pdf',new TextEncoder().encode(raw))).includes('Tongmu'))throw Error('Offline PDF failed')
  console.log('PASS offline PDF')
}

export async function waitForHint(text){
  const end=Date.now()+16000
  while(Date.now()<end){
    const watching=document.body.classList.contains('watching')
    if(text ? watching&&document.querySelector('#live-title').textContent.includes(text) : !watching)return
    await new Promise(resolve=>setTimeout(resolve,100))
  }
  throw Error('Live hint timeout '+text+' / '+document.querySelector('#live-title').textContent+' / '+document.querySelector('#message').textContent)
}

export function checkEvidence(){
  const proof=document.querySelector('#live-proof'),text=document.querySelector('#live-text')
  const suggestion=text.textContent
  if(!proof.checkVisibility()||!suggestion.includes('观测值'))throw Error('Missing advice')
  proof.click()
  if(!/正常|合格|通过/.test(text.textContent))throw Error('Missing screen evidence')
  proof.click()
  if(text.textContent!==suggestion)throw Error('Advice was not restored')
}
