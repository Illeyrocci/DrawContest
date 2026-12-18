"""Fold normalization and export the compact model in portable, exact float32."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from train import *
import hashlib
net=model().eval()
net.load_state_dict(torch.load(out/'best.pt',map_location='cpu',weights_only=True))
names=vocabulary()
valid=np.unique(np.load(out/'train.npz')['y'])
s=(root/'wurst-offline/PixelArtClassifier.wurst').read_text(encoding='utf8')
dictionary=json.loads(s.split('string array englishNames = ')[1].split(']')[0]+']')
mapping=[dictionary.index(names[j]) for j in valid]
state=[]
modules=list(net.children())
for i,m in enumerate(modules):
    if isinstance(m,(nn.Conv2d,nn.Linear)):
        w=m.weight.detach()
        if i+1<len(modules):
            bn=modules[i+1]
            scale=bn.weight.detach()/torch.sqrt(bn.running_var+bn.eps)
            b=bn.bias.detach()-bn.running_mean*scale
            w=w*scale.view(-1,*([1]*(w.ndim-1)))
        else:
            w=w[valid]
            b=m.bias.detach()[valid]
        state.extend([w.numpy().flatten(),b.numpy().flatten()])
values=np.concatenate(state).astype('<f4')
assert np.isfinite(values).all()
binfile=root/'fast/sketch.bin'
binfile.write_bytes(struct.pack('<I',len(mapping))+np.array(mapping,dtype='<u2').tobytes()+values.tobytes())
print(len(mapping),len(values),hashlib.sha256(binfile.read_bytes()).hexdigest())
net.cuda()
print('test (clipart, quickdraw, sketch)',evaluate(net,dataset('test')))
for path in (root/'build/regressions-v2/images').glob('*.png'):
    image=torch.tensor(pixels(path),device='cuda').float()[None,None]/255
    print(path.stem,names[valid[net(image)[0,valid].argmax().item()]])

