"""找突然跳一下的帧：python3 pops.py 目录 动作...  每两帧之间最剧烈的那一小块变化（除以隔了几格）；比前后都大很多的报出来"""
import sys,os,json,numpy as np
from PIL import Image
d=sys.argv[1]
def load(n,t):
    im=Image.open(f'{d}/{n}/{t:04d}.png').convert('RGBA'); bg=Image.new('RGBA',im.size,(206,226,236,255)); bg.alpha_composite(im); return np.asarray(bg.convert('L')).astype(np.float32)
def blk(a,b,s=12):
    x=np.abs(a-b); h,w=(x.shape[0]//s)*s,(x.shape[1]//s)*s; return x[:h,:w].reshape(h//s,s,w//s,s).mean((1,3))
for n in sys.argv[2:]:
    m=json.load(open(f'{d}/{n}/meta.json')); T=m['ticks']; loop=n in('idle','run'); I=[load(n,t) for t in T]; k=len(T); R=[]
    for i in range(1,k+(1 if loop else 0)):
        a,b=I[i-1],I[i%k]; g=(T[i%k]-T[i-1])%m['total'] or 1; B=blk(a,b); j=np.unravel_index(B.argmax(),B.shape); R.append((B.max()/g**.5,j,T[i%k]))
    v=np.array([r[0] for r in R]); out=[]
    for i,(x,j,t) in enumerate(R):
        nb=np.r_[v[max(0,i-3):i],v[i+1:i+4]]; 
        if x>14 and x>2.0*np.median(nb): out.append('%d格 %.0f(旁边%.0f) @%d,%d'%(t,x,np.median(nb),j[1]*12,j[0]*12))
    print(n,k,'帧 中位 %.1f 最大 %.1f'%(np.median(v),v.max()),'突变:',out or '无')
