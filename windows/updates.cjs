const {createPublicKey,verify,createHash,randomUUID}=require('node:crypto')
const {join}=require('node:path')
const {createWriteStream}=require('node:fs')
const {mkdir,rm}=require('node:fs/promises')
const {pipeline}=require('node:stream/promises')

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
async function check(config){
  const response=await fetch('https://raw.githubusercontent.com/'+config.repo+'/desktop-updates/windows.json',
    {signal:AbortSignal.timeout(15000),redirect:'error',cache:'no-store'})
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
async function download(manifest,config,dir,request=fetch){
  const m=validate(manifest,config)
  if(!m)throw Error('已是最新版本')
  const url='https://github.com/'+m.repo+'/releases/download/desktop-v'+m.version+'-'+m.build+'/'+installerName(m)
  const response=await request(url,{signal:AbortSignal.timeout(300000)})
  if(!response.ok)throw Error('下载失败')
  const hash=createHash('sha256')
  await mkdir(dir,{recursive:true})
  const target=join(dir,randomUUID()+'.exe')
  try{
    let size=0
    await pipeline(response.body,async function*(stream){
      for await(const chunk of stream){
        size+=chunk.length
        if(size>m.size)throw Error('安装包大小异常')
        hash.update(chunk)
        yield chunk
      }
    },createWriteStream(target,{flags:'wx',mode:0o700}))
    if(size!==m.size || hash.digest('hex')!==m.sha256)throw Error('安装包校验失败')
    return target
  }catch(error){
    await rm(target,{force:true})
    throw error
  }
}
module.exports={payload,installerName,check,validate,download}
