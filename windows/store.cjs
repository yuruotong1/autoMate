const fs=require('node:fs')
const {join}=require('node:path')

function createStore(folder){
  const file=join(folder,'workspace.json')
  const recovery=file+'.recovery'
  const empty={tasks:[],drafts:[],automatic:true}
  let readOnly=true
  function decode(raw){
    const state=JSON.parse(raw)
    if(!Array.isArray(state.tasks)||!Array.isArray(state.drafts)||typeof state.automatic!=='boolean'||
      !state.tasks.every(t=>typeof t?.title==='string'&&typeof t.due==='string'&&typeof t.owner==='string')||
      !state.drafts.every(d=>typeof d?.title==='string'&&typeof d.text==='string'))throw Error('数据格式异常')
    return state
  }
  function load(){
    if(!fs.existsSync(file)&&!fs.existsSync(recovery)){
      readOnly=false
      return {state:empty}
    }
    for(const source of [file,recovery]){
      try{
        const state=decode(fs.readFileSync(source,'utf8'))
        if(source===recovery && fs.existsSync(file))fs.renameSync(file,file+'.damaged-'+Date.now())
        readOnly=false
        return {state,recovered:source===recovery}
      }catch{}
    }
    return {state:empty,readOnly:true}
  }
  function save(state){
    if(readOnly)throw Error('本地记录损坏，已停止写入')
    const data=JSON.stringify(state)
    decode(data)
    if(Buffer.byteLength(data)>16*1024*1024)throw Error('本地记录过大，请先导出草稿')
    for(const target of [file,recovery]){
      fs.writeFileSync(target+'.tmp',data,{mode:0o600,flush:true})
      fs.renameSync(target+'.tmp',target)
    }
  }
  return {load,save}
}
module.exports={createStore}
