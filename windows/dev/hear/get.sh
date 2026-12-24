set -e; cd /ears; pip install -q sherpa-onnx soundfile numpy 2>&1 | grep -v -i "notice\|root user" || true
python3 - <<'P'
import urllib.request,os,tarfile
H='https://huggingface.co/'; os.makedirs('model',exist_ok=True)
for f in ['encoder.int8.onnx','decoder.int8.onnx','joiner.int8.onnx','tokens.txt']:
    p='model/'+f
    if not os.path.exists(p): urllib.request.urlretrieve(H+'ivrit-ai/zipformer2-66m-streaming-he/resolve/main/sherpa-onnx/'+f,p+'.part'); os.rename(p+'.part',p)
D=H+'datasets/google/fleurs/resolve/main/data/he_il/'
if not os.path.exists('dev.tsv'): urllib.request.urlretrieve(D+'dev.tsv','dev.tsv')
if not os.path.exists('dev'):
    urllib.request.urlretrieve(D+'audio/dev.tar.gz','dev.tgz')
    with tarfile.open('dev.tgz') as t: t.extractall('.',filter='data')
    os.remove('dev.tgz')
P
sha256sum model/*; ls dev | wc -l; echo READY
