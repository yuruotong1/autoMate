const {contextBridge,ipcRenderer,webUtils}=require('electron')
const invoke=channel=>(...args)=>ipcRenderer.invoke(channel,...args)
contextBridge.exposeInMainWorld('desktop',{
  load:invoke('load'),save:invoke('save'),open:invoke('open'),read:invoke('read'),
  forget:invoke('forget'),paste:invoke('paste'),copy:invoke('copy'),export:invoke('export'),
  check:invoke('check'),install:invoke('install'),notify:invoke('notify'),
  livePanel:invoke('live-panel'),liveCheck:invoke('live-check'),liveStop:invoke('live-stop'),
  onLiveEnd:fn=>ipcRenderer.on('live-ended',()=>fn()),
  onProgress:fn=>ipcRenderer.on('update-progress',(_,percent)=>fn(percent)),
  onTasks:fn=>ipcRenderer.on('tasks',()=>fn()),
  drop:file=>{
    const path=webUtils.getPathForFile(file)
    return path?ipcRenderer.invoke('drop',path):null
  }
})
