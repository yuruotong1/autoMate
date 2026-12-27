const {app,BrowserWindow,Menu,Notification,dialog,clipboard,ipcMain,protocol,session}=require('electron')
const fs=require('node:fs')
const fsp=require('node:fs/promises')
const path=require('node:path')
const {randomUUID}=require('node:crypto')
const {spawn}=require('node:child_process')
const updates=require('./updates.cjs')
const config=require('./generated/build.json')
const {createStore}=require('./store.cjs')
const smoke=process.argv.includes('--smoke-test')
const start='tongmu://app/ui/index.html'
const types=['docx','pdf','txt','md','tsv','png','jpg','jpeg','webp']
const sources=new Map()
let win,available,checking,installing
if(smoke){
  const temp=fs.mkdtempSync(path.join(app.getPath('temp'),'tongmu-check-'))
  app.setPath('userData',temp)
  // Chromium may still hold the profile lock when Electron emits 'quit' on Windows.
  app.on('quit',()=>{
    try{fs.rmSync(temp,{recursive:true,force:true,maxRetries:2})}catch{}
  })
  setTimeout(()=>app.exit(2),90000).unref()
}
if(!app.requestSingleInstanceLock())app.quit()
app.on('second-instance',()=>{win?.restore();win?.focus()})
app.setAppUserModelId('com.automate.tongmu')
protocol.registerSchemesAsPrivileged([{scheme:'tongmu',privileges:{
  standard:true,secure:true,supportFetchAPI:true,corsEnabled:true
}}])

function serve(request){
  const url=new URL(request.url)
  const file=url.pathname.slice(1)
  if(url.host!=='app'||! /^(ui|generated)\/[\w./-]+$/.test(file)||file.includes('..'))return new Response(null,{status:404})
  const mime={html:'text/html; charset=utf-8',mjs:'text/javascript',js:'text/javascript',css:'text/css',png:'image/png'}
  return fsp.readFile(path.join(__dirname,file)).then(bytes=>new Response(bytes,{headers:{
    'Content-Type':mime[file.split('.').at(-1)]||'application/octet-stream',
    'Content-Security-Policy':"default-src 'none'; script-src 'self' 'wasm-unsafe-eval'; worker-src 'self'; connect-src 'self' data:; style-src 'self'; img-src 'self' blob: data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
  }}),()=>new Response(null,{status:404}))
}

async function loadSource(file,id=randomUUID(),onlyChanged=false){
  const name=path.basename(file)
  if(!onlyChanged){
    for(const [knownId,known] of sources){
      if(knownId!==id && known.file===file){
        sources.delete(id)
        id=knownId
        break
      }
    }
  }
  try{
    if(!path.isAbsolute(file)||/^[\\/]{2}/.test(file)||!types.includes(path.extname(file).slice(1).toLowerCase()))
      throw Error('请使用本地 Word (.docx)、PDF、文本或截图')
    const info=await fsp.lstat(file)
    if(!info.isFile()||info.size>32*1024*1024)throw Error('请选一份不超过 32 MB 的本地文件')
    const stamp=info.mtimeMs+'-'+info.size
    if(onlyChanged && sources.get(id)?.stamp===stamp)return null
    const bytes=await fsp.readFile(file)
    if(!onlyChanged||sources.has(id))sources.set(id,{file,stamp})
    return {name,id,bytes}
  }catch(error){
    if(onlyChanged && sources.has(id))sources.get(id).stamp=null
    return {name,id,error:error.code?'暂时读不到原件，请检查文件位置':error.message}
  }
}
function handlers(){
  const dir=app.getPath('userData')
  const store=createStore(dir)
  const updateDir=path.join(dir,'installers')
  fsp.rm(updateDir,{force:true,recursive:true}).catch(()=>{})
  function handle(channel,fn){
    ipcMain.handle(channel,(event,...args)=>{
      if(event.senderFrame!==win.webContents.mainFrame||event.senderFrame.url!==start)throw Error('Invalid frame')
      return fn(...args)
    })
  }
  const setProbe=require('./live.cjs').enablePicker(win,start,handle,smoke)
  handle('load',()=>({...store.load(),version:config.version+' · '+config.build,updates:!!config.key}))
  handle('save',state=>store.save(state))
  handle('open',async()=>{
    const result=await dialog.showOpenDialog(win,{properties:['openFile','multiSelections'],filters:[{name:'材料',extensions:types}]})
    if(result.filePaths.length>20)throw Error('一次最多打开 20 份材料')
    return result.filePaths.map(file=>{
      const id=[...sources].find(([,source])=>source.file===file)?.[0] || randomUUID()
      sources.set(id,{file})
      return id
    })
  })
  handle('drop',file=>loadSource(file))
  handle('read',id=>sources.has(id)?loadSource(sources.get(id).file,id,true):null)
  handle('forget',id=>{sources.delete(id)})
  handle('paste',()=>{
    const image=clipboard.readImage()
    if(!image.isEmpty())return {name:'粘贴的截图.png',bytes:image.toPNG()}
    return {name:'粘贴的文字',text:clipboard.readText()}
  })
  handle('copy',text=>clipboard.writeText(String(text)))
  handle('export',async bytes=>{
    if(!(bytes instanceof Uint8Array)||bytes.length>16*1024*1024)throw Error('无法导出草稿')
    const result=await dialog.showSaveDialog(win,{defaultPath:'方法开发计划书.docx',filters:[{name:'Word 文档',extensions:['docx']}]})
    if(result.canceled)return false
    if(!/\.docx$/i.test(result.filePath))throw Error('请使用 .docx 扩展名')
    await fsp.writeFile(result.filePath,bytes)
    return true
  })
  handle('notify',body=>{
    if(!Notification.isSupported()||smoke)return false
    const note=new Notification({title:'桐木 · 今天要跟进',body:String(body).slice(0,140)})
    note.on('click',()=>{win.show();win.focus();win.webContents.send('tasks')})
    note.show()
    return true
  })
  handle('check',async()=>{
    if(!config.key||smoke)return null
    checking??=updates.check(config).finally(()=>{checking=null})
    available=await checking
    // Bind the confirmation to the exact signed offer, including its notes.
    return available && {version:available.version,build:available.build,notes:available.notes,offer:available.signature}
  })
  handle('install',async offer=>{
    const selected=available
    if(!selected||!offer||selected.signature!==offer)return 'changed'
    if(installing||process.platform!=='win32'||smoke)throw Error('无法启动更新')
    installing=true
    try{
      const exe=await updates.download(selected,config,updateDir,fetch,percent=>{
        if(!win.isDestroyed())win.webContents.send('update-progress',percent)
      })
      const child=spawn(exe,['--updated'],{detached:true,stdio:'ignore',windowsHide:false})
      await new Promise((resolve,reject)=>{child.once('spawn',resolve);child.once('error',reject)})
      child.unref()
      app.quit()
    }finally{installing=false}
  })
  return setProbe
}
app.whenReady().then(async()=>{
  protocol.handle('tongmu',serve)
  Menu.setApplicationMenu(null)
  win=new BrowserWindow({width:1040,height:748,minWidth:780,minHeight:580,title:'桐木',
    show:false,icon:path.join(__dirname,'generated/icon.png'),
    webPreferences:{contextIsolation:true,sandbox:true,nodeIntegration:false,preload:path.join(__dirname,'preload.cjs')}})
  const setProbe=handlers()
  win.webContents.setWindowOpenHandler(()=>({action:'deny'}))
  win.webContents.on('will-navigate',event=>event.preventDefault())
  if(smoke)win.webContents.on('console-message',event=>console.log(event.message))
  await win.loadURL(start)
  await win.webContents.executeJavaScript("import('./app.mjs').then(()=>true)")
  win.show()
  if(smoke){
    await win.webContents.executeJavaScript("import('./smoke.mjs').then(m=>m.test())")
    const probe=new BrowserWindow({width:860,height:380,show:false,webPreferences:{sandbox:true,backgroundThrottling:false}})
    // Keep the test independent of the runner's installed CJK fonts.
    const image=fs.readFileSync(path.join(__dirname,'ui/live-probe.png')).toString('base64')
    await probe.loadURL('data:text/html;charset=utf-8,'+encodeURIComponent('<title>Test page</title><body style="font:32px sans-serif;padding:20px"><img src="data:image/png;base64,'+image+'"></body>'))
    probe.showInactive()
    setProbe(probe)
    const run=script=>win.webContents.executeJavaScript(script,true)
    await run("document.querySelector('#follow').click()")
    await run("import('./smoke.mjs').then(m=>m.waitForHint('实际结果'))")
    await run("import('./smoke.mjs').then(m=>m.checkEvidence())")
    await probe.webContents.executeJavaScript("document.body.textContent='TEST 0.2 mm'")
    await run("import('./smoke.mjs').then(m=>m.waitForHint('已核对'))")
    if(!await run("document.querySelector('#live-proof').hidden"))throw Error('Stale evidence after correction')
    await probe.webContents.executeJavaScript("document.title='Another page'")
    await run("import('./smoke.mjs').then(m=>m.waitForHint(null))")
    probe.destroy()
    console.log('PASS local live capture, advice, edit and tab change')
    console.log('PASS desktop workflow')
    app.exit(0)
  }
}).catch(error=>{console.error(error);app.exit(1)})
app.on('window-all-closed',()=>app.quit())
