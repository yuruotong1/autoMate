"""Compare one public test utterance to three synthetic opening-hour labels."""
from probe import lm,model,cache,infer
from PIL import Image,ImageFont,ImageDraw
from pathlib import Path
import os,io
lm.set_min_log_severity(lm.LogSeverity.ERROR)
font=os.getenv('TEST_FONT','/System/Library/Fonts/STHeiti Medium.ttc')
def label(time):
    im=Image.new('RGB',(690,260),'white')
    d=ImageDraw.Draw(im)
    d.text((42,40),'开放时间',fill='#475568',font=ImageFont.truetype(font,34))
    d.text((42,116),time,fill='black',font=ImageFont.truetype(font,65))
    f=io.BytesIO()
    im.save(f,format='JPEG',quality=94)
    return lm.Content.ImageBytes(f.getvalue())
with lm.Engine(str(model),backend=lm.Backend.CPU(thread_count=4),audio_backend=lm.Backend.CPU(),vision_backend=lm.Backend.CPU(),max_num_tokens=2048,cache_dir=str(cache)) as e:
    voice=lm.Content.AudioBytes(Path('sample.wav').read_bytes())
    print(infer(e,['用简体中文逐字转写接下来的语音，不要解释。',voice],100))
    for span in ['09:00 - 15:00','09:00 - 17:00','10:00 - 17:00']:
        print(span,infer(e,['核对语音中说的开放时间与图片中的开放时间是否相同。先写出语音时间，再写图片时间，再说一致或不一致。用24小时制。',label(span),voice],90),flush=True)
    import re
    def hours(content):
        out,ms=infer(e,['只提取开放时间。用24小时制，用数字，严格按HH:MM-HH:MM格式，除此之外不要输出任何文字。',content])
        print(out,ms,flush=True)
        m=re.fullmatch(r'((?:[01]?\d|2[0-3]):[0-5]\d)\s*[-–至]\s*((?:[01]?\d|2[0-3]):[0-5]\d)',out)
        return tuple(t.zfill(5) for t in m.groups()) if m else None
    print('Separate inputs, same model')
    heard=hours(voice)
    for span in ['09:00 - 15:00','09:00 - 17:00','10:00 - 17:00']:
        seen=hours(label(span))
        print(span,'unknown' if not heard or not seen else heard==seen)
