// The previous and candidate installers run sequentially in an isolated CI account.
// Drive the UI in both versions, including the real shutdown/autosave path.
import {_electron as electron} from 'playwright-core'
import assert from 'node:assert/strict'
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
    console.log('PASS preserved task, owner, due date and unsaved editor text after installation')
  }
}finally{
  await app.close()
}
