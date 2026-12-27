import {_electron as electron} from 'playwright-core'
import {fileURLToPath} from 'node:url'
import {isAbsolute,join,normalize} from 'node:path'
import {once} from 'node:events'
import assert from 'node:assert/strict'

const profile=process.argv[2]
assert.ok(profile&&isAbsolute(profile))
const install=process.platform==='win32' && process.env.GITHUB_ACTIONS==='true'
if(install)assert.equal(normalize(profile).toLowerCase(),join(process.env.RUNNER_TEMP,'TongmuProfile').toLowerCase())
const args=['--user-data-dir='+profile,fileURLToPath(new URL('./update-app.cjs',import.meta.url))]
if(process.getuid?.()===0)args.unshift('--no-sandbox')
const app=await electron.launch({args,timeout:30000})
let quit=false
try{
  const page=await app.firstWindow()
  page.setDefaultTimeout(12000)
  const attempts=()=>app.evaluate(()=>globalThis.attempts)
  await page.locator('#update.ready').click()
  await page.getByText('第一份说明').waitFor()
  assert.equal(await attempts(),0)
  // A scheduled check now finds different signed notes for the same build.
  await page.evaluate(()=>window.desktop.check())
  await page.locator('#install').click()
  await page.getByText('第二份说明').waitFor()
  assert.equal(await attempts(),0)
  await page.keyboard.press('Escape')
  await page.locator('#update.ready').click()
  await page.getByText('第二份说明').waitFor()
  assert.equal(await attempts(),0)
  console.log('PASS no download on discovery, stale confirmation or dismissal')
  if(install){
    const exited=once(app.process(),'exit',{signal:AbortSignal.timeout(60000)})
    const download=page.locator('#update:disabled').filter({hasText:'正在下载'}).waitFor({timeout:15000})
    await Promise.all([download,page.locator('#install').click(),exited])
    quit=true
    assert.equal(app.process().exitCode,0)
    console.log('PASS confirmed signed offer started update and closed the staging client')
  }
}finally{
  if(!quit)await app.close()
}
