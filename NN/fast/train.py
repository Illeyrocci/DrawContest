"""Small sketch CNN. Training only, no network access."""
import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parent))
from prepare import *
import torch,time
from torch import nn
import torch.nn.functional as F

def model():
    layers=[]
    for a,b,stride,pool in [(1,24,2,False),(24,32,1,True),(32,64,1,True),(64,96,1,False),(96,96,1,False)]:
        layers.extend([nn.Conv2d(a,b,3,stride,1,bias=False),nn.BatchNorm2d(b),nn.ReLU()])
        if pool: layers.append(nn.MaxPool2d(2))
    return nn.Sequential(*layers,nn.Flatten(),nn.Linear(1536,256,bias=False),nn.BatchNorm1d(256),nn.ReLU(),nn.Dropout(.25),nn.Linear(256,1800))

def dataset(split):
    data=np.load(out/f'{split}.npz')
    return torch.tensor(data['x'],device='cuda')[:,None]/255,torch.tensor(data['y'],device='cuda'),data['source']

def augment(x):
    n=len(x)
    v=torch.rand((n,8),device='cuda')*2-1
    a=v[:,0]*.21
    h=torch.where(v[:,1]>0,1.,-1.)
    t=torch.stack([(1+v[:,2]*.14)*h,a+v[:,3]*.11,v[:,4]*.10,-a*h,1+v[:,5]*.14,v[:,6]*.10],1)
    x=F.grid_sample(x,F.affine_grid(t.view(n,2,3),x.shape,align_corners=False),align_corners=False)
    thick=F.max_pool2d(x,3,1,1)
    return torch.maximum(x, thick*(v[:,7].view(-1,1,1,1)*1.6-.38).clamp(0,1))

def hearts():
    y,x=np.mgrid[-1.2:1.6:32j,-1.45:1.45:32j]
    v=(x**2+y**2-1)**3-x**2*y**3
    mask=torch.tensor(v[::-1].copy()<=0,device='cuda').float()[None,None]
    return torch.cat([mask,mask+F.max_pool2d(-mask,3,1,1),mask+F.max_pool2d(-mask,5,1,2)])

@torch.no_grad()
def evaluate(net,split):
    x,y,source=split
    pred=torch.cat([net(b).argmax(1) for b in x.split(512)])
    good=(pred==y).cpu().numpy()
    return [round(float(np.mean(good[source==s]))*100,2) for s in sorted(set(source))]

if __name__=='__main__':
    torch.manual_seed(140)
    torch.backends.cudnn.allow_tf32=True
    x,y,src=dataset('train')
    dev=dataset('dev')
    ids=torch.cat([torch.arange(len(x)),torch.tensor(np.where(src=='known-regression')[0]).repeat(30),torch.tensor(np.where(src=='openmoji')[0]).repeat(4)]).cuda()
    ids=torch.cat([ids,torch.arange(len(x),len(x)+3,device='cuda').repeat(50)])
    x=torch.cat([x,hearts()])
    y=torch.cat([y,torch.full((3,),vocabulary().index('heart'),device='cuda')])
    net=model().to(device='cuda',memory_format=torch.channels_last)
    opt=torch.optim.AdamW(net.parameters(),lr=.003,fused=True)
    epochs=45
    schedule=torch.optim.lr_scheduler.OneCycleLR(opt,.003,epochs=epochs,steps_per_epoch=(len(ids)+511)//512,pct_start=.12)
    scaler=torch.amp.GradScaler('cuda')
    best=0
    start=time.time()
    for e in range(epochs):
        net.train()
        for ix in ids[torch.randperm(len(ids),device='cuda')].split(512):
            img=augment(x[ix]).contiguous(memory_format=torch.channels_last)
            opt.zero_grad(set_to_none=True)
            with torch.autocast('cuda',dtype=torch.float16):
                loss=F.cross_entropy(net(img),y[ix],label_smoothing=.035)
            scaler.scale(loss).backward()
            scaler.step(opt)
            scaler.update()
            schedule.step()
        net.eval()
        scores=evaluate(net,dev)
        if sum(scores)>best:
            best=sum(scores)
            torch.save(net.state_dict(),out/'best.pt')
        print(e+1,round(time.time()-start,1),round(loss.item(),3),scores,flush=True)
    net.load_state_dict(torch.load(out/'best.pt',weights_only=True))
    print('test',evaluate(net,dataset('test')))
