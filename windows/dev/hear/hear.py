# How well and how fast the Hebrew hearing model hears: people reading sentences aloud (Google FLEURS, he_il, CC-BY-4.0).
import sys, time, glob, csv, re, os
import numpy as np, sherpa_onnx, soundfile as sf
M='/ears/model'; N=int(os.environ.get('N','60')); T=int(os.environ.get('T','2'))
r=sherpa_onnx.OnlineRecognizer.from_transducer(tokens=f'{M}/tokens.txt',encoder=f'{M}/encoder.int8.onnx',decoder=f'{M}/decoder.int8.onnx',joiner=f'{M}/joiner.int8.onnx',model_type='zipformer2',num_threads=T)
def hear(a,sr):
    s=r.create_stream(); s.accept_waveform(sr,a); s.accept_waveform(sr,np.zeros(int(1.5*sr),dtype=np.float32)); s.input_finished()
    while r.is_ready(s): r.decode_stream(s)
    return r.get_result(s)
def words(t): return re.sub(r'[^\w\s]','',re.sub(r'[\u0591-\u05c7"\'׳״]','',t.replace('-',' ').replace('־',' '))).split()
def dist(a,b):
    d=list(range(len(b)+1))
    for i,x in enumerate(a,1):
        p,d[0]=d[0],i
        for j,y in enumerate(b,1): p,d[j]=d[j],min(d[j]+1,d[j-1]+1,p+(x!=y))
    return d[-1]
rows=[l.rstrip('\n').split('\t') for l in open('/ears/dev.tsv',encoding='utf8')]; bad=tot=0; sec=cpu=0.0; shown=0
for x in rows[:N]:
    f=f'/ears/dev/{x[1]}'
    if not os.path.exists(f): continue
    a,sr=sf.read(f,dtype='float32',always_2d=True); a=a.mean(axis=1); t=time.time(); h=hear(a,sr); cpu+=time.time()-t; sec+=len(a)/sr
    w,g=words(x[3]),words(h); bad+=dist(w,g); tot+=len(w)
    if shown<6: shown+=1; print('  said ',' '.join(w)[:110]); print('  heard',' '.join(g)[:110])
print(f'threads {T}: {tot} words, wrong {100*bad/max(tot,1):.1f}%, {sec:.0f} s of speech in {cpu:.1f} s = {sec/max(cpu,.01):.0f} times faster than speech')
