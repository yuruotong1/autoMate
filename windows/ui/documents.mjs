import {unzipSync,zipSync,strToU8,strFromU8} from '../generated/zip.mjs'
const assets=new URL('../generated/',import.meta.url).href
const xml=text=>text.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g,'').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')

export function wordFile(text){
  const paragraphs=text.split('\n').map(line=>'<w:p><w:r><w:t xml:space="preserve">'+xml(line)+'</w:t></w:r></w:p>').join('')
  return zipSync({
    '[Content_Types].xml':strToU8('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>'),
    '_rels/.rels':strToU8('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'),
    'word/document.xml':strToU8('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'+paragraphs+'</w:body></w:document>')
  })
}

function readWord(bytes){
  let found=false
  const files=unzipSync(bytes,{filter:entry=>{
    if(entry.name!=='word/document.xml')return false
    if(found || entry.originalSize>8*1024*1024)throw Error('Word 正文过大或格式异常')
    found=true
    return true
  }})
  if(!found)throw Error('请用 Word 另存为 .docx 再打开')
  const source=strFromU8(files['word/document.xml'])
  if(/<!DOCTYPE/i.test(source))throw Error('不支持这份文档的格式')
  const doc=new DOMParser().parseFromString(source,'application/xml')
  const body=doc.getElementsByTagNameNS('*','body')[0]
  if(!body||doc.querySelector('parsererror'))throw Error('无法读取 Word 正文')
  const rows=[]
  const elements=(node,name)=>Array.from(node.getElementsByTagNameNS('*',name))
  const content=node=>elements(node,'t').map(t=>t.textContent).join('')
  for(const block of body.children){
    if(block.localName==='tbl'){
      for(const row of elements(block,'tr'))rows.push(elements(row,'tc').map(content).join('\t'))
    }else if(block.localName==='p')rows.push(content(block))
    else for(const p of elements(block,'p'))rows.push(content(p))
  }
  return rows.join('\n')
}

async function readPDF(bytes){
  const pdf=await import('../generated/pdf.mjs')
  pdf.GlobalWorkerOptions.workerSrc=assets+'pdf.worker.mjs'
  const job=pdf.getDocument({data:bytes,isEvalSupported:false,useWasm:false,
    cMapUrl:assets+'cmaps/',cMapPacked:true,standardFontDataUrl:assets+'standard_fonts/'})
  try{
    const doc=await job.promise
    if(doc.numPages>200)throw Error('请把 PDF 拆成每份 200 页以内')
    const pages=[]
    for(let i=1;i<=doc.numPages;i++){
      const page=await doc.getPage(i)
      const {items}=await page.getTextContent()
      const text=items.map(item=>(item.str||'')+(item.hasEOL?'\n':'')).join('')
      if(!text.trim())throw Error('第 '+i+' 页没有可读文字，请把扫描页作为截图导入')
      pages.push(text)
      page.cleanup()
    }
    return pages.join('\n')
  }finally{await job.destroy()}
}

async function readImage(bytes){
  const blob=new Blob([bytes])
  const bitmap=await createImageBitmap(blob)
  const pixels=bitmap.width*bitmap.height
  bitmap.close()
  if(pixels>24000000)throw Error('图片太大，请截取需要核对的部分')
  const worker=await createOCR()
  try{return (await worker.recognize(blob)).data.text.replace(/(?<=[\u3400-\u9fff]) +(?=[\u3400-\u9fff：:])/g,'')}
  finally{await worker.terminate()}
}

export async function readDocument(name,bytes){
  if(!bytes.length || bytes.length>32*1024*1024)throw Error('请选一份不超过 32 MB 的非空文件')
  const ext=name.split('.').at(-1).toLowerCase()
  if(ext==='docx')return readWord(bytes)
  if(ext==='pdf')return readPDF(bytes)
  if(['jpg','jpeg','png','webp'].includes(ext))return readImage(bytes)
  if(!['txt','md','tsv'].includes(ext))throw Error('请使用 Word (.docx)、PDF、纯文本或截图')
  if(bytes[0]===255 && bytes[1]===254)return new TextDecoder('utf-16le').decode(bytes)
  try{return new TextDecoder('utf-8',{fatal:true}).decode(bytes)}
  catch{return new TextDecoder('gb18030',{fatal:true}).decode(bytes)}
}

export async function createOCR(languages=['chi_sim','eng']){
  if(!window.Tesseract)await new Promise((resolve,reject)=>{
    const script=document.createElement('script')
    script.onload=resolve
    script.onerror=reject
    script.src=assets+'tesseract.min.js'
    document.head.append(script)
  })
  return window.Tesseract.createWorker(languages,1,{
    workerPath:assets+'worker.min.js',corePath:assets+'core.wasm.js',
    langPath:assets.slice(0,-1),workerBlobURL:false,cacheMethod:'none'
  })
}
