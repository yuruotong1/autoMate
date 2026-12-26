"""Create disposable synthetic inputs. No desktop, user voice or audio playback."""
import ctypes as ct
import os
from pathlib import Path
import wave
import audioop
import espeakng_loader
from PIL import Image, ImageDraw, ImageFont

folder=Path('fixtures')
folder.mkdir(exist_ok=True)
font=os.getenv('TEST_FONT','/System/Library/Fonts/STHeiti Medium.ttc')
def sheet(file,title,rows):
    im=Image.new('RGB',(840,520),'#F3F5F7')
    d=ImageDraw.Draw(im)
    def line(x,y,text,size,color='#1F3143'):
        d.text((x,y),text,font=ImageFont.truetype(font,size),fill=color)
    line(55,34,title,37)
    for i,(key,value) in enumerate(rows):
        y=108+78*i
        d.rounded_rectangle((44,y,796,y+66),8,fill='white')
        line(66,y+18,key,28,'#506880')
        if value:line(325,y+18,value,28)
        else:d.line((326,y+50,737,y+50),fill='#A4ADB7',width=2)
    im.save(folder/(file+'.jpg'),quality=92)

meeting=[('议题','新版本上线'),('参会人员','小周、小陈'),('待办事项','准备上线清单'),('负责人','小周'),('截止日期','')]
case=[('功能模块','文件导出'),('测试步骤','点击导出'),('预期结果','保存文件'),('实际结果',''),('测试环境','安卓手机')]
sheet('meeting','例会纪要',meeting)
sheet('test','回归验证记录',case)
sheet('sample','只读示例 · 例会纪要模板',meeting)
sheet('done','例会纪要',meeting[:-1]+[('截止日期','周三')])
sheet('other','家用采购清单',[('水果','苹果'),('蔬菜','胡萝卜'),('牛奶','两瓶'),('备注','')])
sheet('owner','例会纪要',meeting[:3]+[('负责人',''),('截止日期','周三')])
speech=espeakng_loader.load_library()
rate=speech.espeak_Initialize(2,0,os.fsencode(espeakng_loader.get_data_path()),0)
assert rate>0 and speech.espeak_SetVoiceByName(b'cmn')==0
speech.espeak_SetParameter(1,145,0)
buf=bytearray()
@ct.CFUNCTYPE(ct.c_int,ct.c_void_p,ct.c_int,ct.c_void_p)
def callback(p,n,_):
    if p and n>0:buf.extend(ct.string_at(p,n*2))
    return 0
speech.espeak_SetSynthCallback(callback)
for key,phrase in [('ask','请帮我检查一下，这份文档漏填了什么？'),('stop','先别检查，我还没写完。'),('weather','明天会下雨吗？')]:
    buf.clear()
    text=phrase.encode()
    assert speech.espeak_Synth(text,len(text)+1,0,1,0,1,None,None)==0
    assert len(buf)>rate
    with wave.open(str(folder/(key+'.wav')),'wb') as f:
        f.setparams((1,2,16000,0,'NONE','not compressed'))
        pcm,_=audioop.ratecv(bytes(buf),2,1,rate,16000,None)
        f.writeframes(pcm)
    print(key,rate,round(len(buf)/2/rate,2))
speech.espeak_Terminate()
