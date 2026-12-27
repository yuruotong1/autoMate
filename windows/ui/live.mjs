import {LiveFrames} from './live-frames.mjs'
import {createOCR} from './documents.mjs'
import {advice,sceneName,sensitive} from './live-model.mjs'

const api=window.desktop
const $=id=>document.getElementById(id)
let active

function display(title,body='',line=''){
  const proof=$('live-proof')
  proof.hidden=!line
  proof.textContent='查看原句'
  let shown=false
  proof.onclick=line?()=>{
    shown=!shown
    proof.textContent=shown?'查看建议':'查看原句'
    $('live-text').textContent=shown?'「'+line+'」':body
  }:null
  $('live-title').textContent=title
  $('live-text').textContent=body
}

export function setupLive(toast){
  const button=$('follow')
  const stop=(message='')=>{
    if(!active)return
    const {stream,video,worker,timer,watchdog}=active
    active=null
    clearInterval(timer)
    clearTimeout(watchdog)
    stream?.getTracks().forEach(track=>track.stop())
    video.srcObject=null
    worker?.terminate()
    api.liveStop().finally(()=>{button.disabled=false})
    document.body.classList.remove('watching')
    display('')
    $('live-scene').onchange=null
    $('live-scene').value=''
    button.focus()
    if(message)toast(message)
  }
  api.onLiveEnd(()=>stop())
  $('live-stop').onclick=()=>stop()
  window.addEventListener('beforeunload',()=>stop())
  document.addEventListener('keydown',e=>{
    if(e.key==='Escape'&&active)stop()
  })
  button.onclick=async()=>{
    if(active)return
    button.disabled=true
    const video=document.createElement('video')
    const current=active={video}
    const end=message=>{if(current===active)stop(message)}
    const failed=()=>end('无法继续识别，已停止跟随。请检查窗口后重试。')
    try{
      const stream=await navigator.mediaDevices.getDisplayMedia({audio:false,video:{frameRate:{max:3}}})
      if(active!==current){stream.getTracks().forEach(t=>t.stop());return}
      current.stream=stream
      const track=stream.getVideoTracks()[0]
      track.onended=track.onmute=()=>end('已停止跟随窗口')
      if(!await api.livePanel())return end('窗口已变化，请重新选择')
      if(active!==current)return
      document.body.classList.add('watching')
      display('正在本机识别…')
      $('live-stop').focus()
      current.watchdog=setTimeout(failed,30000)
      video.srcObject=stream
      video.muted=true
      await video.play()
      const model=await (await fetch('../generated/live-model.json')).json()
      if(current!==active)return
      const worker=await createOCR(['chi_sim'])
      if(current!==active){worker.terminate();return}
      current.worker=worker
      clearTimeout(current.watchdog)
      watch(current,model,end,failed)
    }catch(error){
      if(!current.stream && ['NotAllowedError','AbortError'].includes(error.name))end()
      else failed()
    }
  }
}

// Sample a small luminance preview. Only OCR a changed, settled image once,
// and reject an in-flight result after a change, title switch or stop.
function watch(current,model,end,failed){
  const {video,worker}=current
  const preview=document.createElement('canvas'),frame=document.createElement('canvas')
  preview.width=640;preview.height=360
  const frames=new LiveFrames(preview.width)
  const context=preview.getContext('2d',{willReadFrequently:true})
  let changed=0,revision=0,processed=0,busy=false,next=0,checking=false,checked=-Infinity
  function invalidate(){
    changed=performance.now()
    revision++
    display('正在跟随 · 本机识别')
  }
  $('live-scene').onchange=invalidate
  async function tick(){
    const now=performance.now()
    if(!checking&&now-checked>=1000){
      checking=true;checked=now
      api.liveCheck().then(ok=>{if(!ok)end('窗口或标题已变化，已停止跟随')})
        .catch(failed).finally(()=>checking=false)
    }
    if(!video.videoWidth || video.readyState<2)return
    context.drawImage(video,0,0,preview.width,preview.height)
    const data=context.getImageData(0,0,preview.width,preview.height).data
    if(frames.change(data)){invalidate();return}
    if(busy||processed===revision||now-changed<700||now<next)return
    const token=revision
    busy=true
    current.watchdog=setTimeout(failed,30000)
    try{
      if(!await api.liveCheck())return end('已停止跟随窗口')
      if(current!==active||token!==revision)return
      next=now+3000
      const scale=Math.min(video.videoWidth>1400?1:1.4,2200/Math.max(video.videoWidth,video.videoHeight))
      frame.width=video.videoWidth*scale;frame.height=video.videoHeight*scale
      frame.getContext('2d').drawImage(video,0,0,frame.width,frame.height)
      const {data:{text}}=await worker.recognize(frame)
      frame.width=0
      if(current!==active||token!==revision)return
      if(sensitive(text))return end('检测到登录或敏感信息，已停止跟随')
      if(!await api.liveCheck())return end('已停止跟随窗口')
      if(current!==active||token!==revision)return
      const hint=advice(model,text,$('live-scene').value)
      processed=token
      if(hint)display(sceneName(hint.scene)+' · '+hint.field,hint.message,hint.excerpt)
      else display(text.trim()?'已核对可见内容 · 暂无建议':'等待清晰的文字')
    }finally{
      busy=false
      clearTimeout(current.watchdog)
    }
  }
  current.timer=setInterval(()=>tick().catch(failed),360)
}
