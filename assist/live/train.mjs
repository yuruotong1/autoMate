// Train once at build time, without user documents or remote model APIs.
// Each class is a specific revision a person can make. Class zero abstains.
import {writeFileSync} from 'node:fs'
const classes=[
  {scene:'',field:'',hint:'',examples:[
    '今天会议改到下午三点举行','回归结果分析培训课程','请填写以下测试结果和证据','项目计划已经发布','打开浏览器查看消息',
    '负责人小林将于周四提交验收资料','会议决定由张华明天整理报告','跟进任务已完成','后续安排已确认','时间安排见附表',
    '测试结果符合标准，记录见附件','测试结果测得偏差为零点二毫米','实测温度为二十摄氏度','检测数据已上传至系统',
    '重复测量三次记录每次读数','验证方案采用平行样本重复试验','验证设计已完成','检测参数见方法说明',
    '提交时间已经确定','验证报告编写指南','试验计划模板和填表说明','日程安排稍后见','这次体验很好','一切正常','能否尽快安排','请问什么时候提交','系统自动反馈处理进度','平台会尽快反馈结果',
    '新增负责人和截止日期','会议纪要如何编写','正在进行系统测试','打开测试报告','讨论后续工作计划','申请人正在等待审批'
  ]},
  {scene:'test',field:'实际结果',hint:'补上实际观测值或操作现象，再附截图或日志编号。',examples:[
    '回归验证全部通过','回归测试一切正常','检查完毕均为正常','本轮验证结论为通过','测试结果没有异常','测试执行结果正常',
    '测试记录均为合格','检查结果为合格','实测结果通过','本次实测正常','验证结果符合预期','实际表现正常',
    '测试已完成结果正常','用例执行成功','回归用例都跑通了','功能测试没问题','检测结论符合要求','实测情况符合预期',
    '本轮测试全部成功','复测结果均合格','测试结果无异常','测试情况良好','执行结果通过','检测结果一切正常','试验结果合格','本轮验证结果正常','复验结果一切正常','实测一切正常'
  ]},
  {scene:'meeting',field:'截止日期',hint:'把模糊的时间换成具体日期，例如“周五 17:00 前提交”。',examples:[
    '小周负责整理报告尽快完成','会后尽快跟进处理','材料提交时间待定','行动项晚点安排','截止时间另行通知','张华后续抓紧落实',
    '小林负责会后尽快提交','会后整理材料日期未定','请尽快补交报告','下次会议前后再确认时间','后续材料提交时间再议',
    '完成时间尚未确定','纪要整理好后尽快发出','请相关人员尽早安排复核','项目组尽快跟进','行动计划日期后续确定',
    '交付时间稍后再定','负责人跟进时间待确认','任务尽快完成','截止日期再商量','会后尽早反馈','整改时间另行安排',
    '提交日期另行确认','会后抓紧补齐资料','安排人员近期提交','会后抽空补充记录','请各单位近期提交清单','近期完成报告并提交'
  ]},
  {scene:'plan',field:'验证设计',hint:'写清样品数量、重复次数和判定方法，方便别人复现。',examples:[
    '验证设计视情况安排','抽取部分样品进行试验','选取适量样本重复测量','适当增加重复试验次数','验证方法待定',
    '验证方案后续补充','验证次数视情况而定','选择若干样品进行验证','进行多次重复试验','适量抽样进行检测',
    '样品数量另行确定','重复测试次数暂定','验证条件根据实际情况调整','重复性试验适当开展','选取少量样品进行测试',
    '验证过程将酌情进行','样本量尚未确定','验证设计多次测量取平均','重复测量若干次','视情况开展验证工作',
    '待确定验证方案','试验重复次数待确认','适当抽取样本验证','重复次数根据需要确定','重复几次测量后比较','样本量暂定','本次验证的样本量待定','样本量待讨论'
  ]}
]
function features(text){
  const tokens=new Set()
  for(let i=0;i<text.length;i++)for(let n=2;n<=3&&i+n<=text.length;n++)tokens.add(text.slice(i,i+n))
  return [...tokens]
}
const corpus=classes.flatMap(({examples},y)=>examples.map(text=>({y,tokens:features(text)})))
const frequency=new Map()
for(const {tokens} of corpus)for(const token of tokens)frequency.set(token,(frequency.get(token)||0)+1)
const vocabulary=[...frequency.keys()].filter(t=>frequency.get(t)>1).sort()
const indices=new Map(vocabulary.map((token,i)=>[token,i]))
const samples=corpus.map(({tokens,y})=>({y,ids:tokens.filter(t=>indices.has(t)).map(t=>indices.get(t))}))
// Multinomial logistic regression on length-normalized character n-grams.
const weights=vocabulary.map(()=>classes.map(()=>0))
for(let epoch=0;epoch<80;epoch++){
  for(let i=0;i<samples.length;i++){
    const {ids,y}=samples[(i*37+epoch)%samples.length]
    if(!ids.length)continue
    const norm=Math.sqrt(ids.length)
    const scores=classes.map((_,k)=>Math.exp(ids.reduce((a,id)=>a+weights[id][k],0)/norm))
    const sum=scores.reduce((a,b)=>a+b)
    for(const id of ids)for(let k=0;k<classes.length;k++){
      weights[id][k]+=0.16*((k===y?1:0)-scores[k]/sum)/norm
    }
  }
}
// A high score still needs positive evidence and no contradicting detail.
const guards=[
  ['','',''],
  ['正常|成功|跑通|通过|合格|无异常|没有异常|没问题|符合|良好','[0-9]|[一二三四五六七八九十百]+[度秒次米]|日志|截图|附件|证据|未通过|不合格|不符合|异常值|不正常|失败|未成功|合格率|通过率|实测偏差|实际测得|部分通过|百分之',
   '(实测|测得|读数|实际结果|偏差|误差|观测值).{0,10}[0-9]'],
  ['尽快|尽早|抓紧|抽空|近期|待定|另行|未定|未确定|待确认|再定|再议|再商量|稍后|晚点','今天|明天|后天|周[一二三四五六日天]|星期|[0-9]|无需|不用|已完成|系统|平台|自动回复|自动反馈',
   '(日期|截止|期限|最晚|时间).{0,8}(今天|明天|后天|周[一二三四五六日天]|星期|[0-9]+[-年/月.][0-9]+)'],
  ['若干|几次|多次|适量|适当|少量|部分|视情况|根据需要|酌情|待定|暂定|未确定|待确认|后续补充|另行','[0-9]|[一二三四五六七八九十百]+[份组次个件批]|已确定',
   '(次数|抽取|重复|样本量|样品数量).{0,6}[0-9一二三四五六七八九十百]+[份组次个件批]']
]
// Only for an explicitly visible, empty field. Never fabricate its value.
const prompts={
  '产品名称':'按送检单写出产品全名，便于和报告核对。',
  '软件版本':'从「关于」页面复制实际测试的版本号。',
  '测试环境':'补上设备、系统版本和影响测试的环境条件。',
  '预期结果':'写出可以核对的预期现象或数值范围。',
  '实际结果':'写出实测读数或实际出现的现象。',
  '证据编号':'填入对应的截图、日志或原始记录编号。',
  '会议时间':'按会议通知补上日期和起止时间。',
  '参会人员':'按签到记录核对参加会议的人。',
  '会议议题':'用一句话写清这次需要决定的事。',
  '待办事项':'写清要交付什么，怎样才算完成。',
  '负责人':'确认由谁交付，再写下负责人的姓名。',
  '截止日期':'和负责人约定具体的交付日期。',
  '方法名称':'写明要测的对象和特性。',
  '需求与缺口':'说明现有方法还不能解决什么问题。',
  '适用范围':'写明适用的样品类型和测量范围。',
  '技术依据':'列出采用的标准编号和版本。',
  '检测参数':'补充检测项目、单位和量程。',
  '判定与记录':'写明判定依据，以及原始结果如何记录。',
  '样品与环境':'说明样品处理方式和环境条件。',
  '验证设计':'写清样品数量、重复次数和判定方法。',
  '证据与交付':'列出要保存的原始记录和交付件。'
}
const model={prompts,skip:'[?？]|能否|可否|请问|是否|如何|怎么办|教程|示例|模板|举例|请勿|不要|比如|例如|[吗呢嘛][。!！]?$',
  threshold:1.8,margin:1.2,classes:classes.map(({scene,field,hint},i)=>({scene,field,hint,require:guards[i][0],exclude:guards[i][1],nearby:guards[i][2]})),
  weights:Object.fromEntries(vocabulary.map((t,i)=>[t,weights[i].map(v=>+v.toFixed(6))]))}
writeFileSync(process.argv[2],JSON.stringify(model))
