const {createPublicKey,verify,createHash,randomUUID}=require('node:crypto')
const {join}=require('node:path')
const {mkdir,open,rename,rm}=require('node:fs/promises')

const maxSize=350*1024*1024
function payload(m){
  return Buffer.from(JSON.stringify(['tongmu:windows:x64:v1',m.repo,m.version,m.build,m.size,m.sha256,m.notes]))
}
function installerName(m){
  return 'Tongmu-'+m.version+'-'+m.build+'-win-x64.exe'
}
function validate(manifest,config){
  const m=manifest
  if(m.repo!==config.repo || typeof m.version!=='string' || !/^\d{1,6}\.\d{1,6}\.\d{1,6}$/.test(m.version)
     || !Number.isSafeInteger(m.build) || m.build<1 || !Number.isSafeInteger(m.size) || m.size<=0 || m.size>maxSize
     || typeof m.notes!=='string' || m.notes.length>8192 || typeof m.sha256!=='string' || !/^[a-f0-9]{64}$/.test(m.sha256))
    throw Error('无效的更新信息')
  const key=createPublicKey({format:'jwk',key:{kty:'OKP',crv:'Ed25519',x:Buffer.from(config.key,'base64').toString('base64url')}})
  if(!verify(null,payload(m),key,Buffer.from(m.signature,'base64')))throw Error('更新签名不匹配')
  if(m.build<=config.build)return null
  const old=config.version.split('.').map(Number)
  for(const [i,n] of m.version.split('.').map(Number).entries()){
    if(n<old[i])return null
    if(n>old[i])break
  }
  return m
}
async function check(config,request=fetch){
  // Some corporate networks allow GitHub's API but not its raw file host.
  // Both routes point at the same signed manifest. Never retry a bad signature.
  const options={redirect:'error',cache:'no-store',credentials:'omit'}
  let response
  try{
    response=await request('https://raw.githubusercontent.com/'+config.repo+'/desktop-updates/windows.json',
      {...options,signal:AbortSignal.timeout(10000)})
  }catch{}
  if(!response?.ok){
    await response?.body?.cancel()
    response=await request('https://api.github.com/repos/'+config.repo+'/contents/windows.json?ref=desktop-updates',
      {...options,signal:AbortSignal.timeout(10000),headers:{Accept:'application/vnd.github.raw+json'}})
  }
  if(!response.ok)throw Error('无法读取更新列表')
  const chunks=[]
  let size=0
  for await(const chunk of response.body){
    size+=chunk.length
    if(size>65536)throw Error('更新信息过大')
    chunks.push(chunk)
  }
  return validate(JSON.parse(Buffer.concat(chunks)),config)
}
async function download(manifest,config,dir,request=fetch,progress=()=>{}){
  const m=validate(manifest,config)
  if(!m)throw Error('已是最新版本')
  const url='https://github.com/'+m.repo+'/releases/download/desktop-v'+m.version+'-'+m.build+'/'+installerName(m)
  const response=await request(url,{signal:AbortSignal.timeout(300000)})
  if(!response.ok)throw Error('下载失败')
  const hash=createHash('sha256')
  await mkdir(dir,{recursive:true})
  const target=join(dir,randomUUID()+'.exe')
  const partial=target+'.part'
  // Opening the stream lazily can race cleanup when the first chunk is
  // oversized or the network fails before the file descriptor is ready.
  const handle=await open(partial,'wx',0o600)
  let size=0,reported=0
  async function* chunks(){
    for await(const chunk of response.body){
      size+=chunk.length
      if(size>m.size)throw Error('安装包大小异常')
      hash.update(chunk)
      yield chunk
      const percent=Math.min(99,Math.floor(size*100/m.size))
      if(percent>reported){reported=percent;progress(percent)}
    }
  }
  try{
    try{
      await handle.writeFile(chunks())
      if(size!==m.size || hash.digest('hex')!==m.sha256)throw Error('安装包校验失败')
      await handle.sync()
    }finally{await handle.close()}
    await rename(partial,target)
    return target
  }catch(error){
    await rm(partial,{force:true})
    throw error
  }
}
module.exports={payload,installerName,check,validate,download}
