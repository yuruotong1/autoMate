// Build from local, checksum-pinned inputs. No downloads at app startup.
import {readFileSync,writeFileSync,mkdirSync,copyFileSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import {createHash} from 'node:crypto'
const [model,ort,tok,notices,dest]=process.argv.slice(2)
if(!dest)throw Error('Expected model dir, onnxruntime-web dir, tokenizers dir, notices dir and output dir')
const dir=resolve(dest),assets=join(dir,'assets')
mkdirSync(assets,{recursive:true})
for(const [root,path,file,digest] of [
 [model,'bge.onnx','bge.onnx','15b717c382bcb518ba457b93ea6850ede7f4f1cd8937454aa06972366cd19bcc'],
 [model,'bge-tokenizer.json','tokenizer.json','48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26'],
 [ort,'dist/ort.wasm.bundle.min.mjs','ort.mjs','cace3b98bee45c1c40ed04e07b984fb66012acacb702e6aecd9008239bf35e99'],
 [ort,'dist/ort-wasm-simd-threaded.mjs','ort-wasm-simd-threaded.mjs','90a557d15c02bac4504d95b67f431d8594635ed2a0a62a7f2cd83d090ff91d3e'],
 [ort,'dist/ort-wasm-simd-threaded.wasm','ort.wasm','45eaee27761ad883742a8d4b8fce1538d60ce43b51adf1726fafccc59b8c1a15'],
 [tok,'dist/tokenizers.min.mjs','tokenizers.mjs','4878884d45fb48400e0cdb3c9ba1af906ea737260c7beda874aaae3b3490edd6'],
 [tok,'LICENSE','tokenizers-LICENSE','c71d239df91726fc519c6eb72d318ec65820627232b2f796219e87dcf35d0ab4'],
 [notices,'LICENSE','ort-LICENSE','2f07c72751aed99790b8a4869cf2311df85a860b22ded05fa22803587a48922c'],
 [notices,'ThirdPartyNotices.txt','ThirdPartyNotices.txt','e9e90971a8e75a9a8ac0c6412e29c1202d079998389915aa485f46c816c3b4cc']
]){
 const data=readFileSync(join(root,path))
 if(createHash('sha256').update(data).digest('hex')!==digest)throw Error('Unexpected asset '+path)
 writeFileSync(join(assets,file),data)
}
for(const file of ['engine.mjs','local.mjs','suggest.mjs','policy.mjs','NOTICE.md'])copyFileSync(new URL(file,import.meta.url),join(dir,file))
const {createEncoder,compileProfiles}=await import(pathToFileURL(join(dir,'engine.mjs')))
const encoder=await createEncoder(file=>readFileSync(join(assets,file)))
try{
 const profiles=JSON.parse(readFileSync(new URL('../../experiments/router/profiles.json',import.meta.url)))
 const refs=await compileProfiles(encoder,profiles)
 writeFileSync(join(assets,'refs.json'),JSON.stringify(refs))
}finally{await encoder.close()}
