import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {LiveFrames} from '../ui/live-frames.mjs'
import {advice,sensitive} from '../ui/live-model.mjs'

const model=JSON.parse(readFileSync(new URL('../generated/live-model.json',import.meta.url)))
test('held-out Chinese screen lines identify a specific edit',()=>{
  for(const [text,scene,field] of [
    ['回归 验证 结果 正常','test','实际结果'],
    ['请小周尽快提交复核材料','meeting','截止日期'],
    ['抽取若干样品重复测量','plan','验证设计']
  ]){
    const hint=advice(model,'工具栏\n'+text)
    assert.equal(hint?.field,field,text)
    assert.equal(hint.scene,scene)
    assert.equal(hint.line,2)
    assert.equal(advice(model,text,scene==='test'?'meeting':'test'),undefined)
  }
})
test('abstain on concrete, contradictory, private or unrelated pages',()=>{
  for(const text of [
    '验证码\n回归验证结果正常','Sign in\n请小周尽快提交复核材料','计划书模板\n抽取若干样品重复测量',
    '如何抽取若干样品重复测量','回归验证结果正常，实测误差为 0.2 ℃','回归测试未通过',
    '请小周周五前尽快提交复核材料','抽取十份样品重复测量三次','预览下一页','测试记录','会议纪要\n负责人：小李',
    '回归验证结果正常\n实测偏差 0.2 mm','验收结果合格率为百分之八十',
    '负责人：小李\n待办事项：请小周尽快提交复核材料\n截止日期：2027-01-02',
    '抽取若干样品重复测量\n样品数量：10 份','回归验证结果正常，截图见附件','会议改为下午三点','实测温度为 23 度','方法名称：低温'
  ])assert.equal(advice(model,text),undefined,text)
  assert.ok(sensitive('P a s s w o r d'))
})
test('visible fields take priority over prose, no inference about offscreen fields',()=>{
  assert.equal(advice(model,'测试记录\n回归验证结果正常\n证 据 编 号：待补充').field,'证据编号')
  assert.equal(advice(model,'会议纪要\n待办事项：交报告'),undefined)
  assert.equal(advice(model,'测试记录\n实际结果：通过').field,'实际结果')
  assert.equal(advice(model,'测试记录\n实际结果：读数 8.2'),undefined)
})

test('shared Chinese page regression cases',()=>{
  const cases=JSON.parse(readFileSync(new URL('../../tests/live-cases.json',import.meta.url)))
  for(const [expected,pages] of Object.entries(cases)){
    for(const page of pages)assert.equal(advice(model,page)?.scene||'none',expected,page)
  }
})

test('a blinking caret settles, but edits and undo still trigger a fresh read',()=>{
  const frame=new LiveFrames(48)
  const paper=new Uint8ClampedArray(48*32*4).fill(255)
  const caret=paper.slice()
  for(let y=4;y<17;y++)caret.fill(0,(y*48+14)*4,(y*48+15)*4)
  assert.ok(frame.change(paper,0))
  assert.ok(frame.change(caret,400))
  for(let n=2;n<=10;n++)assert.equal(frame.change(n%2?caret:paper,n*400),false)
  assert.ok(frame.change(caret,8000),'a later one-stroke edit must be read')
  const digit=caret.slice()
  digit.fill(0,(10*48+5)*4,(10*48+11)*4)
  assert.ok(frame.change(digit,8200))
  assert.ok(frame.change(caret,8600))
})

test('live meetings locate only explicit blanks and explain what to add',()=>{
  const page='会议纪要\n待办事项：核对报告\n负责人：小张\n待办事项：查找负责人'
  assert.equal(advice(model,page),undefined)
  const hint=advice(model,page+'\n负责人：')
  assert.equal(hint?.field,'负责人')
  assert.equal(hint.line,5)
  assert.match(hint.message,/姓名/)
  assert.equal(advice(model,page+'\n负责人：小林'),undefined)
  assert.match(advice(model,page+'\n截止日期：')?.message,/交付日期/)
  assert.match(advice(model,'测试记录\n证据编号：')?.message,/截图/)
  assert.match(advice(model,'方法开发计划书\n验证设计：')?.message,/重复次数/)
})
