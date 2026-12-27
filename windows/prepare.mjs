import {readFileSync,writeFileSync,mkdirSync,copyFileSync,cpSync,rmSync} from 'node:fs'
import {createCanvas,loadImage} from '@napi-rs/canvas'
import {fileURLToPath} from 'node:url'

import {execFileSync} from 'node:child_process'

process.chdir(fileURLToPath(new URL('.',import.meta.url)))
const config=JSON.parse(readFileSync('package.json'))
const version=process.env.AUTOMATE_VERSION || config.version
const build=Number(process.env.AUTOMATE_BUILD || 29)
const key=process.env.AUTOMATE_UPDATE_PUBLIC_KEY || ''
const repo=process.env.GITHUB_REPOSITORY || 'yuruotong1/autoMate'
if(!/^\d+\.\d+\.\d+$/.test(version) || !Number.isSafeInteger(build) || build<1 ||
   !/^[\w.-]+\/[\w.-]+$/.test(repo) || (key && Buffer.from(key,'base64').length!==32))
  throw Error('Invalid desktop build configuration')
rmSync('generated',{recursive:true,force:true})
mkdirSync('generated')
execFileSync(process.execPath,['../assist/live/train.mjs','generated/live-model.json'])
writeFileSync('generated/build.json',JSON.stringify({version,build,key,repo}))
copyFileSync('../studio-model.mjs','generated/scenes.mjs')
const canvas=createCanvas(256,256)
canvas.getContext('2d').drawImage(await loadImage('../imgs/logo.png'),0,0,256,256)
writeFileSync('generated/icon.png',canvas.toBuffer('image/png'))

// Only ship local browser libraries and the two OCR language packs.
for(const [src,dest] of [
  ['fflate/esm/browser.js','zip.mjs'],
  ['pdfjs-dist/build/pdf.mjs','pdf.mjs'],['pdfjs-dist/build/pdf.worker.mjs','pdf.worker.mjs'],
  ['pdfjs-dist/cmaps','cmaps'],['pdfjs-dist/standard_fonts','standard_fonts'],
  ['tesseract.js/dist/tesseract.min.js','tesseract.min.js'],
  ['tesseract.js/dist/worker.min.js','worker.min.js'],
  ['tesseract.js-core/tesseract-core-lstm.wasm.js','core.wasm.js'],
  ...['chi_sim','eng'].map(lang=>['@tesseract.js-data/'+lang+'/4.0.0_best_int/'+lang+'.traineddata.gz',lang+'.traineddata.gz'])
]) cpSync('node_modules/'+src,'generated/'+dest,{recursive:true})
const notices=['../LICENSE','node_modules/fflate/LICENSE','node_modules/pdfjs-dist/LICENSE',
  'node_modules/tesseract.js/LICENSE.md','node_modules/tesseract.js-core/LICENSE']
writeFileSync('generated/licenses.txt','Tesseract chi_sim and eng language data · Apache-2.0\n\n'+
  notices.map(path=>path+'\n'+readFileSync(path,'utf8')).join('\n\n'))
