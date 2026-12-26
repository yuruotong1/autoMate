// Shared by desktop workers and WebViews. The host supplies local asset bytes.
const unit=x=>{
 const length=Math.sqrt(x.reduce((n,v)=>n+v*v,0))
 if(!Number.isFinite(length)||!length)throw Error('Invalid embedding')
 return x.map(v=>v/length)
}
export async function createEncoder(read){
 const [ort,{Tokenizer},wasm,weights,json]=await Promise.all([
  import('./assets/ort.mjs'),import('./assets/tokenizers.mjs'),
  read('ort.wasm'),read('bge.onnx'),read('tokenizer.json')
 ])
 ort.env.wasm.numThreads=1
 ort.env.wasm.wasmBinary=wasm
 ort.env.logLevel='error'
 const tokenizer=new Tokenizer(JSON.parse(new TextDecoder().decode(json)),{})
 const session=await ort.InferenceSession.create(weights,{executionProviders:['wasm'],logSeverityLevel:3})
 return {
  async encode(text){
   const {ids}=tokenizer.encode(text.slice(0,4096))
   if(ids.length>256)ids.splice(255,ids.length-256)
   const tensor=values=>new ort.Tensor('int64',BigInt64Array.from(values,BigInt),[1,ids.length])
   const inputs={input_ids:tensor(ids),attention_mask:tensor(ids.map(()=>1)),token_type_ids:tensor(ids.map(()=>0))}
   const output=await session.run(inputs)
   try{
    const first=output.last_hidden_state
    if(first.dims[2]!==512)throw Error('Unexpected model output')
    return unit(Array.from(first.data.subarray(0,512)))
   }finally{for(const t of Object.values(output))t.dispose()}
  },
  close:()=>session.release()
 }
}
export async function compileProfiles(encoder,groups){
 const raw=[]
 for(const group of groups){
  if(group.length<2)throw Error('Two examples per class required')
  const vectors=[]
  for(const text of group)vectors.push(await encoder.encode(text))
  raw.push(vectors)
 }
 const all=raw.flat()
 const center=all[0].map((_,k)=>all.reduce((s,v)=>s+v[k],0)/all.length)
 const refs=raw.map(group=>group.map(v=>unit(v.map((x,k)=>x-center[k]))))
 return {center,refs}
}
export async function createRouter(read){
 const {center,refs}=JSON.parse(new TextDecoder().decode(await read('refs.json')))
 const encoder=await createEncoder(read)
 return {
  async score(text){
   const vector=await encoder.encode(text)
   const q=unit(vector.map((v,i)=>v-center[i]))
   return refs.map(group=>{
    const scores=group.map(v=>v.reduce((s,x,i)=>s+x*q[i],0)).sort((a,b)=>b-a)
    return (scores[0]+scores[1])/2
   })
  },
  close:encoder.close
 }
}
