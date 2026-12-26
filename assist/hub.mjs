import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {StdioClientTransport} from '@modelcontextprotocol/sdk/client/stdio.js'
import {join} from 'node:path'
const base=import.meta.dirname,dir=join(base,'guides')
const actions={inspect_fields:'检查缺项',window_text:'识别窗口文字',locate_label:'标记画面位置',read_text_file:'读取本地标准'}
export async function hub(){
 const clients=[],tools=new Map()
 async function connect(args,allowed){
   const client=new Client({name:'lark',version:'0.1.0'})
   clients.push(client)
   await client.connect(new StdioClientTransport({command:process.execPath,args,stderr:'inherit'}))
   for(const t of (await client.listTools()).tools)if(allowed.includes(t.name))tools.set(t.name,client)
 }
 const close=()=>Promise.all(clients.map(c=>c.close()))
 try{
  await connect([join(base,'vision.mjs')],['inspect_fields','locate_label','window_text'])
  await connect([join(base,'node_modules/@modelcontextprotocol/server-filesystem/dist/index.js'),'--read-only',dir],['read_text_file'])
 }catch(e){await close();throw e}
 async function call(name,args){
   if(!tools.has(name))throw Error('Tool unavailable')
   if(name==='read_text_file'){
     if(!['meeting','evidence'].includes(args.guide))throw Error('Unknown guide')
     args={path:join(dir,args.guide+'.txt')}
   }
   const result=await tools.get(name).callTool({name,arguments:args},undefined,{timeout:16000})
   if(result.isError||result.content[0]?.type!=='text')throw Error('Tool failed')
   const value=result.content[0].text
   return name==='read_text_file'?value.trim():JSON.parse(value)
 }
 return {call,close,tools:[...tools.keys()].map(id=>({id,name:actions[id]}))}
}
