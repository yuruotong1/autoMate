const {desktopCapturer,Menu,powerMonitor,screen}=require('electron')

// Only expose window titles to the native picker. Never send the renderer a
// list of other windows, display sources, thumbnails or arbitrary source IDs.
function enablePicker(win,start,handle,smoke){
  const web=win.webContents,session=web.session
  let chosen,restore,probe,menu
  const allowed=(contents,permission)=>permission==='display-capture' &&
    contents===web && !web.isDestroyed() && web.getURL()===start
  session.setPermissionCheckHandler(allowed)
  session.setPermissionRequestHandler((contents,permission,reply)=>reply(allowed(contents,permission)))
  const windows=()=>desktopCapturer.getSources({types:['window'],thumbnailSize:{width:0,height:0}})
  const valid=async()=>{
    const selection=chosen
    if(!selection)return false
    if(smoke)return !!probe && !probe.isDestroyed() && selection.name===probe.getTitle()
    const sources=await windows()
    return chosen===selection && sources.some(s=>s.id===selection.id && s.name===selection.name)
  }
  function reset(){
    chosen=null
    if(!restore||win.isDestroyed())return
    win.setAlwaysOnTop(false)
    win.setMinimumSize(780,580)
    win.setBounds(restore.bounds)
    if(restore.maximized)win.maximize()
    restore=null
  }
  function stop(){
    menu?.closePopup(win)
    if(chosen&&!web.isDestroyed())web.send('live-ended')
    reset()
  }
  powerMonitor.on('lock-screen',stop)
  powerMonitor.on('suspend',stop)
  win.on('minimize',stop)
  web.on('did-start-navigation',stop)
  web.on('render-process-gone',stop)
  win.on('closed',()=>{
    chosen=null
    powerMonitor.off('lock-screen',stop)
    powerMonitor.off('suspend',stop)
  })
  session.setDisplayMediaRequestHandler(async(request,respond)=>{
    if(chosen||menu||!request.userGesture||!request.videoRequested||request.audioRequested||
       !request.frame||request.frame!==web.mainFrame||request.frame.url!==start)return respond({})
    let done=false
    function finish(source){
      if(done)return
      done=true
      menu=null
      if(!source||web.isDestroyed()||win.isMinimized())return respond({})
      chosen={id:source.id,name:source.name}
      respond({video:smoke?probe.webContents.mainFrame:source})
    }
    try{
      if(smoke)return finish(probe && {name:probe.getTitle()})
      // The last segment only identifies the capture implementation.
      const own=win.getMediaSourceId().split(':')[1]
      const choices=(await windows()).filter(s=>s.id.startsWith('window:') && s.id.split(':')[1]!==own &&
        s.name.trim() && !/密码|口令|验证码|登录|解锁|password|signin|login|passcode|2fa|私钥|密钥/i.test(s.name.replace(/\s/g,'')))
      menu=Menu.buildFromTemplate([
        {label:choices.length?'选择一个窗口 · 仅在本机识别':'没有可跟随的窗口',enabled:false},
        {type:'separator'},
        ...choices.map(s=>({label:s.name.replaceAll('&','&&'),click:()=>finish(s)})),
        {type:'separator'},{label:'取消',click:()=>finish()}
      ])
      menu.popup({window:win,callback:()=>setImmediate(()=>finish())})
    }catch{finish()}
  })
  handle('live-check',valid)
  handle('live-stop',reset)
  handle('live-panel',async()=>{
    if(!await valid()||restore)return false
    const bounds=win.getNormalBounds(),maximized=win.isMaximized()
    restore={bounds,maximized}
    const {x,y,width,height}=screen.getDisplayMatching(win.getBounds()).workArea
    if(maximized)win.unmaximize()
    win.setMinimumSize(370,190)
    win.setBounds({x:x+width-418,y:y+height-220,width:400,height:202})
    win.setAlwaysOnTop(true)
    return true
  })
  return source=>{probe=source}
}
module.exports={enablePicker}
