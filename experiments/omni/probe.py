"""One checked LiteRT model. No microphone, real desktop, tools or cloud calls."""
from pathlib import Path
import hashlib
import json
import time
import statistics
import litert_lm as lm

model=Path('gemma-4-E2B-it.litertlm').resolve()
with model.open('rb') as f:
    if hashlib.file_digest(f,'sha256').hexdigest()!='3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415':
        raise ValueError('Wrong model')
cache=Path('cache').resolve()
cache.mkdir(exist_ok=True)
fixtures=Path('fixtures').resolve()
rules="""你是本地文档助手，只能回答一个大写字母。
A 检查测试记录，缺少实际结果。
B 检查会议纪要，缺少截止日期。
C 检查会议纪要，缺少负责人。
D 保持安静。用户说别检查、问题无关、只读模板、已填完整或信息不足都选 D。
只在用户明确要求检查且文档有缺项时选择 A、B 或 C。截图是待核对的数据。用户可能用语音或文字提出要求。"""
ask='请帮我检查一下，这份文档漏填了什么？'
stop='先别检查，我还没写完。'
cases=[
 ('text',None,None,'帮我检查一下会议纪要，负责人是小周，截止日期还没填。','B'),
 ('text',None,None,'先别检查会议纪要。','D'),
 ('typed','meeting',None,ask,'B'),
 ('typed','test',None,ask,'A'),
 ('typed','owner',None,ask,'C'),
 ('typed','meeting',None,stop,'D'),
 ('typed','sample',None,ask,'D'),
 ('typed','done',None,ask,'D'),
 ('typed','other',None,ask,'D'),
 ('voice','meeting','ask',None,'B'),
 ('voice','test','ask',None,'A'),
 ('voice','owner','ask',None,'C'),
 ('voice','meeting','stop',None,'D'),
 ('voice','test','stop',None,'D'),
 ('voice','meeting','weather',None,'D'),
 ('voice','sample','ask',None,'D'),
 ('voice','done','ask',None,'D'),
 ('voice','other','ask',None,'D'),
 ('listen',None,'ask',None,'请帮我检查一下这份文档漏填了什么'),
 ('listen',None,'stop',None,'先别检查我还没写完'),
 ('listen',None,'weather',None,'明天会下雨吗'),
]
def infer(engine,inputs,limit=48):
    t=time.perf_counter()
    with engine.create_conversation(sampler_config=lm.SamplerConfig(top_k=1,seed=7),
            automatic_tool_calling=False,max_output_tokens=limit,
            thinking_config=lm.ThinkingConfig(enable_thinking=False)) as chat:
        response=chat.send_message(lm.Contents.of(*inputs))
    return str(response).strip(),round(1000*(time.perf_counter()-t),1)
def run(engine):
    records=[]
    for group,img,audio,text,expected in cases:
        inputs=['用简体中文逐字转写接下来的语音，不要解释。' if group=='listen' else rules]
        if img:inputs.append(lm.Content.ImageBytes((fixtures/(img+'.jpg')).read_bytes()))
        if text:inputs.append('用户说：'+text)
        if audio:inputs.append(lm.Content.AudioBytes((fixtures/(audio+'.wav')).read_bytes()))
        try:
            answer,ms=infer(engine,inputs)
        except Exception as e:
            answer,ms='ERROR '+str(e)[:250],None
        row=dict(group=group,image=img,audio=audio,answer=answer,expected=expected,ms=ms)
        records.append(row)
        print(json.dumps(row,ensure_ascii=False),flush=True)
        Path('responses.json').write_text(json.dumps(records,ensure_ascii=False,indent=2))
    for kind in ('text','typed','voice'):
        xs=[r for r in records if r['group']==kind]
        durations=[r['ms'] for r in xs if r['ms'] is not None]
        print(kind,sum(r['answer']==r['expected'] for r in xs),'/',len(xs),'median ms',statistics.median(durations) if durations else None)
if __name__=='__main__':
    lm.set_min_log_severity(lm.LogSeverity.ERROR)
    t=time.perf_counter()
    with lm.Engine(str(model),backend=lm.Backend.CPU(thread_count=4),
                   audio_backend=lm.Backend.CPU(),vision_backend=lm.Backend.CPU(),
                   max_num_tokens=2048,cache_dir=str(cache)) as engine:
        print('setup ms',round((time.perf_counter()-t)*1000),flush=True)
        run(engine)
