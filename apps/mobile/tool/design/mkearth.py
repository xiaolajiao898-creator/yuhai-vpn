"""海岸线距离图 assets/images/earth.webp（无损）：
R 离岸距离，0.5 是海岸，正负各 1.6 度；G 离海岸多深，0–12 度，用来上颜色；
B 离最近一条等深线多远，0.5 正好在线上，正负各 0.6 度。
等深线不能只靠 G 画：8 位只能分到 0.047 度，比屏幕上一个像素还粗，线会有锯齿；B 细 10 倍。

用法：python3 mkearth.py <land50m.json> <land110m.json> <输出 earth.webp>（约 3 分钟）
两个 json 是 Natural Earth 的陆地轮廓（公有领域），取自 npm 包 world-atlas 的 land-50m.json / land-110m.json，
用 topojson-client 转成 [[外圈, 洞, …], …]，坐标是经纬度。
"""
import json, os, sys, cv2, numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt as edt
W,H=8192,4096
def raster(f,minarea=0):
    im=np.zeros((H,W),np.uint8)
    for poly in json.load(open(f)):
        rings=[np.array(r,float) for r in poly]; o=rings[0]; a=abs(np.dot(o[:,0],np.roll(o[:,1],1))-np.dot(o[:,1],np.roll(o[:,0],1)))/2*np.cos(np.radians(o[:,1].mean()))
        if a<minarea: continue
        def un(r):
            if r[:,1].min()<-89: return r                 # 南极洲：数据自带收边
            x=r[:,0].copy(); d=np.diff(x); d=d-360*np.round(d/360); x=np.r_[x[0],x[0]+np.cumsum(d)]; return np.c_[x,r[:,1]]
        U=[un(r) for r in rings]; c0=U[0][:,0].mean(); U=[np.c_[u[:,0]-360*np.round((u[:,0].mean()-c0)/360),u[:,1]] for u in U]
        for of in ((0,) if rings[0][:,1].min()<-89 else (-360,0,360)):
            if U[0][:,0].max()+of<-180 or U[0][:,0].min()+of>180: continue
            m=np.zeros((H,W),np.uint8); q=[((np.c_[(r[:,0]+of+180)/360*W,(90-r[:,1])/180*H])*16).round().astype(np.int32) for r in U]; cv2.fillPoly(m,q,255,cv2.LINE_8,4); im|=m
    return im>127
def dist(m):
    """球面近似距离（度）：每个纬度带把经度方向按 cos 缩放。用分带 EDT，带内误差很小。"""
    P=W//8; mm=np.concatenate([m[:,-P:],m,m[:,:P]],1); sy=180/H; out=np.zeros((H,W),np.float32); bands=48; bh=H//bands
    for b in range(bands):
        y0=b*bh; y1=H if b==bands-1 else y0+bh; pad=int(14/sy); a,z=max(0,y0-pad),min(H,y1+pad); lat=90-(y0+y1)/2*sy; c=max(np.cos(np.radians(lat)),.05); k=2 if c<.5 else 1
        sub=mm[a:z,::k]; d=edt(~sub,sampling=(sy,360/W*c*k))-edt(sub,sampling=(sy,360/W*c*k)); d=d[y0-a:y1-a,P//k:P//k+W//k]; out[y0:y1]=np.repeat(d,k,1)[:,:W]
    return out
fine=dist(raster(sys.argv[1],.02)); coarse=dist(raster(sys.argv[2],2.2)); coarse=cv2.GaussianBlur(np.concatenate([coarse[:,-600:],coarse,coarse[:,:600]],1),(0,0),26)[:,600:-600]
T=(2048,1024); f=cv2.resize(fine,T,interpolation=cv2.INTER_AREA); c=cv2.resize(coarse,T,interpolation=cv2.INTER_AREA)

LEVELS=[1.15,2.55,4.35,6.7]            # 和 shaders/planet.frag 里的一致
def zigzag(d):
    """每条线附近斜率是 1，过线为 0；两条线中间折返。折返处也会过 0，着色器用 G 排除。"""
    x,y=[LEVELS[0]-.6],[-.6]
    for a,b in zip(LEVELS,LEVELS[1:]):
        m=(a+b)/2; h=(b-a)/4; x+=[a,a+h,m,b-h]; y+=[0,h,0,-h]
    x+=[LEVELS[-1],LEVELS[-1]+.6]; y+=[0,.6]
    return np.interp(d,x,y)

q=lambda v:(np.clip(v,0,1)*255).round().astype(np.uint8)
img=np.stack([q(.5-f/3.2),q(c/12),q(.5+zigzag(c)/1.2)],-1)
out=sys.argv[3]; Image.fromarray(img).save(out,lossless=True,method=6,exact=True); print(img.shape,os.path.getsize(out)//1024,'KB')
