// The previous and candidate installers run sequentially in an isolated CI account.
// Drive the UI in both versions, including the real shutdown/autosave path.
import {_electron as electron} from 'playwright-core'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {randomUUID} from 'node:crypto'
import path from 'node:path'
import {fileURLToPath} from 'node:url'

const [stage,exe,dir]=process.argv.slice(2)
assert.ok(['seed','verify'].includes(stage))
assert.ok(dir && path.isAbsolute(dir))
const development=exe==='local'
const args=['--user-data-dir='+dir]
if(development){
  args.push(fileURLToPath(new URL('../',import.meta.url)))
  if(process.getuid?.()===0)args.unshift('--no-sandbox')
}
const app=await electron.launch({executablePath:development?undefined:exe,args,timeout:30000})
try{
  const page=await app.firstWindow()
  page.setDefaultTimeout(10000)
  await page.locator('#before').waitFor()
  const profile=await app.evaluate(({app})=>app.getPath('userData'))
  assert.equal(path.normalize(profile).toLowerCase(),path.normalize(dir).toLowerCase())
  const task='复核温度记录仪报告'
  const draft='测量计划\n方法名称：低温重复性\n验证设计：连续测试三次'
  if(stage==='seed'){
    await page.locator('[data-page=tasks]').click()
    await page.locator('#newTask').click()
    await page.locator('#title').fill(task)
    if(await page.locator('#owner').isHidden())await page.locator('#preview').click()
    await page.locator('#owner').fill('小林')
    await page.locator('#due').fill('2035-01-02')
    await page.locator('#saveTask').click()
    await page.locator('[data-page=drafts]').click()
    await page.locator('#draft').click()
    await page.locator('#editor').fill(draft)
    // Quit without blurring the editor or waiting for its debounce interval.
  }else{
    await page.locator('[data-page=tasks]').click()
    assert.equal(await page.locator('.task').count(),1)
    await page.locator('[data-edit]').click()
    assert.equal(await page.locator('#title').inputValue(),task)
    assert.equal(await page.locator('#owner').inputValue(),'小林')
    assert.equal(await page.locator('#due').inputValue(),'2035-01-02')
    await page.keyboard.press('Escape')
    await page.locator('[data-page=drafts]').click()
    await page.locator('[data-draft]').click()
    assert.equal(await page.locator('#editor').inputValue(),draft)
    if(process.platform==='win32')await verifyWindow(page,draft)
    console.log('PASS preserved task, owner, due date and unsaved editor text after installation')
  }
}finally{
  await app.close()
}

// Exercise the installed app's real Windows capture path. The test picker
// accepts only our own synthetic window and never falls back to the display.
async function verifyWindow(page,draft){
  const name='Tongmu sample '+randomUUID()
  const image=readFileSync(new URL('../ui/live-probe.png',import.meta.url)).toString('base64')
  const before=await page.evaluate(()=>[innerWidth,innerHeight])
  await app.evaluate(async({BrowserWindow,Menu,desktopCapturer},{name,image})=>{
    const probe=new BrowserWindow({width:800,height:460,x:0,y:0,show:false,webPreferences:{sandbox:true}})
    const body='<title>'+name+'</title><style>body{padding:40px;background:white}i{display:inline-block;width:2px;height:18px;background:black;animation:blink 1s steps(1) infinite}@keyframes blink{50%{opacity:0}}</style><img width="432" src="data:image/png;base64,'+image+'"><i></i>'
    await probe.loadURL('data:text/html;charset=utf-8,'+encodeURIComponent(body))
    probe.showInactive()
    await new Promise(resolve=>setTimeout(resolve,400))
    const id=probe.getMediaSourceId().split(':')[1]
    const sources=await desktopCapturer.getSources({types:['window'],thumbnailSize:{width:0,height:0}})
    const own=sources.filter(s=>s.name===name)
    if(own.length!==1||own[0].id.split(':')[1]!==id)throw Error('Missing own Windows capture source')
    const original=Menu.prototype.popup
    Menu.prototype.popup=function({callback}){
      Menu.prototype.popup=original
      const item=this.items.find(item=>item.label===name)
      if(!probe.isDestroyed()&&item)item.click()
      callback()
    }
  },{name,image})
  await page.locator('#follow').click()
  try{
    await page.locator('#live-title').filter({hasText:'实际结果'}).waitFor({timeout:25000})
  }catch(error){
    console.log('Capture status',await page.locator('#live-title').textContent(),await page.locator('#message').textContent())
    throw error
  }
  await page.locator('#live-proof').click()
  assert.match(await page.locator('#live-text').innerText(),/通过|正常|合格/)
  await page.locator('#live-stop').click()
  await page.locator('#follow:enabled').waitFor()
  assert.equal(await page.locator('#live-text').textContent(),'')
  await page.waitForFunction(([w,h])=>innerWidth===w&&innerHeight===h,before)
  assert.equal(await page.locator('#editor').inputValue(),draft)
  await app.evaluate(({BrowserWindow},name)=>BrowserWindow.getAllWindows().find(w=>w.getTitle()===name)?.destroy(),name)
  console.log('PASS Windows native single-window capture with blinking caret, evidence and restored draft')
}
