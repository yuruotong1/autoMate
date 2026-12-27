import {readFileSync,readdirSync} from 'node:fs'
import {join} from 'node:path'
import assert from 'node:assert/strict'

const locked=JSON.parse(readFileSync('assist/package-lock.json')).packages
console.log('Runtime dependencies · licenses are included in assist/node_modules and Node-LICENSE.')
const mit=readFileSync('LICENSE','utf8').slice(readFileSync('LICENSE','utf8').indexOf('Permission is hereby granted'))
for(const [path,entry] of Object.entries(locked)) {
  if(!path || entry.dev)continue
  assert.match(entry.resolved,/^https:\/\/registry\.npmjs\.org\//)
  const folder=join('assist',path)
  const pkg=JSON.parse(readFileSync(join(folder,'package.json')))
  assert.equal(pkg.version,entry.version)
  const file=readdirSync(folder).find(s=>/^(licen[cs]e|copying)/i.test(s))
  console.log('\n'+pkg.name+' '+pkg.version+' · '+entry.license)
  if(file)console.log('assist/'+path+'/'+file)
  else{
    assert.equal(entry.license,'MIT')
    assert.ok(pkg.author)
    console.log('Package author:',pkg.author,'\nSource:',pkg.repository.url,'\nMIT License\n'+mit)
  }
}
