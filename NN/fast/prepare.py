"""Prepare normalized 32x32 foreground images from the project training split."""
from pathlib import Path
from concurrent.futures import ProcessPoolExecutor
import csv, io, json, struct, random, collections
import numpy as np
from PIL import Image

root=Path(__file__).resolve().parents[1]
out=root/'build'/'fast'
def pixels(path):
    with Image.open(path) as im:
        a=np.asarray(im.convert('RGB'))
    ink=255-a.min(2)
    y,x=np.where(ink>32)
    if not len(x): return np.zeros((32,32),np.uint8)
    x0,x1,y0,y1=map(int,(x.min(),x.max(),y.min(),y.max()))
    side=max(x1-x0+1,y1-y0+1)
    coord=(np.arange(64)*2-63)*side
    xx=((x0+x1+1)*112+coord*2)//224
    yy=((y0+y1+1)*112+coord*2)//224
    crop=np.pad(ink,36)[np.ix_(yy+36,xx+36)]
    return ((crop.reshape(32,2,32,2).sum((1,3))*255+int(ink.max())*2)//(4*int(ink.max()))).astype(np.uint8)

def vocabulary():
    with open(root/'inference-only/pixelart.bin','rb') as f:
        f.seek(175698436)
        n=int.from_bytes(f.read(2),'big')
        names=[]
        for _ in range(n):
            names.append(f.read(int.from_bytes(f.read(2),'big')).decode('ascii'))
            f.seek(2052,1)
    return names

def prepare(split, pool):
    ids={v:i for i,v in enumerate(vocabulary())}
    rng=random.Random(100)
    rows=list(csv.DictReader(open(root/f'build/audited-v2/{split}.tsv',encoding='utf8'),delimiter='\t'))
    rng.shuffle(rows)
    limit=collections.Counter()
    selected=[]
    for row in rows:
        name,source=row['object'],row['source']
        if name not in ids:continue
        if split!='train' and not source.startswith('domainnet'):continue
        if split!='train' and limit[source]>=700:continue
        if source in ('lvis','oxford-pets','stanford-dogs') and limit[name]>=14:continue
        limit[name]+=1
        limit[source]+=1
        selected.append((row['image'],ids[name],source))
    print(split,len(selected),len(set(r[1] for r in selected)),flush=True)
    data=np.empty((len(selected),32,32),np.uint8)
    for i,image in enumerate(pool.map(pixels,[r[0] for r in selected],chunksize=100)):
        data[i]=image
        if i%10000==0:print(i,flush=True)
    np.savez(out/f'{split}.npz',x=data,y=np.array([r[1] for r in selected]),source=np.array([r[2] for r in selected]))
if __name__=='__main__':
    out.mkdir(exist_ok=True)
    with ProcessPoolExecutor(6) as pool:
        for split in ('train','dev','test'):prepare(split,pool)
