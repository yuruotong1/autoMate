"""CPU-only comparison with a local, pinned BGE-small-zh ONNX export."""
import sys,time,json,hashlib
from pathlib import Path
import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer
root=Path(sys.argv[1])
model=(root/'bge.onnx').read_bytes()
if hashlib.sha256(model).hexdigest()!='15b717c382bcb518ba457b93ea6850ede7f4f1cd8937454aa06972366cd19bcc':
    raise ValueError("unexpected model file")
tok=(root/'bge-tokenizer.json').read_bytes()
if hashlib.sha1(b'blob '+str(len(tok)).encode()+b'\0'+tok).hexdigest()!='cdb3043fc938fc918c06e66cf704c2ba58f88747':
    raise ValueError("unexpected tokenizer")
stream='--stream' in sys.argv
req=json.loads(sys.stdin.readline())
def ms():return time.perf_counter_ns()/1e6
start=ms()
opts=ort.SessionOptions()
opts.intra_op_num_threads=2
opts.inter_op_num_threads=1
opts.add_session_config_entry("session.intra_op.allow_spinning","0")
session=ort.InferenceSession(model,sess_options=opts,providers=["CPUExecutionProvider"])
tokenizer=Tokenizer.from_str(tok.decode())
tokenizer.enable_truncation(max_length=256)
def unit(x):
    return x/max(np.linalg.norm(x),1e-9)
def vector(text):
    r=tokenizer.encode(text)
    params={k:np.asarray([v],dtype=np.int64) for k,v in
            [('input_ids',r.ids),('attention_mask',r.attention_mask),('token_type_ids',r.type_ids)]}
    out=session.run(None,{k.name:params[k.name] for k in session.get_inputs()})[0]
    return unit(out[0,0])
seeds=[np.array([vector(t) for t in group]) for group in req['profiles']]
center=np.concatenate(seeds).mean(axis=0)
refs=[np.array([unit(v-center) for v in group]) for group in seeds]
def score(text):
    x=unit(vector(text)-center)
    return [float(np.sort(a@x)[-2:].mean()) for a in refs]
if stream:
    for line in sys.stdin:
        print(json.dumps(score(json.loads(line))),flush=True)
    sys.exit(0)
setup=ms()-start
first=ms()
scores=[score(req['texts'][0])]
first=ms()-first
scores.extend(score(t) for t in req['texts'][1:])
times=[]
for _ in range(req['repeats']):
    row=[]
    for t in req['texts']:
        a=ms()
        score(t)
        row.append(ms()-a)
    times.append(row)
print(json.dumps(dict(encoder="bge-small-zh-v1.5 ONNX quantized, CPU x2",dimension=len(center),setupMs=setup,firstMs=first,scores=scores,warmMs=times)))
