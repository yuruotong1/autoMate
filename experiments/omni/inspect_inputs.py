"""Follow-up on the same fixtures. This is diagnosis, not a second test set."""
from probe import lm,fixtures,model,cache,infer
lm.set_min_log_severity(lm.LogSeverity.ERROR)
with lm.Engine(str(model),backend=lm.Backend.CPU(thread_count=4),
               audio_backend=lm.Backend.CPU(),vision_backend=lm.Backend.CPU(),
               max_num_tokens=2048,cache_dir=str(cache)) as e:
    for k in ('meeting','test','owner','done','sample','other'):
        image=lm.Content.ImageBytes((fixtures/(k+'.jpg')).read_bytes())
        print(k,infer(e,[image,'只抄录截图中的标题和各行文字。逐行输出左边的字段名和右边的值，右侧为空时写「空」。不要猜。'],120),flush=True)
    for k in ('ask','stop','weather'):
        voice=lm.Content.AudioBytes((fixtures/(k+'.wav')).read_bytes())
        print(k,infer(e,['Transcribe the following speech segment in Chinese into Chinese text. Only output the transcription, with no newlines.',voice]),flush=True)
