"""把 sprites/<动作>/格.png 裁边、压成 WebP、打包成 assets/aili/<动作>.bin
python3 pack_sprites.py [动作 ...]   Q 画质  Z 再缩小"""
import os,sys,json,struct,io,numpy as np
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
from shot import plug
S=os.environ.get('SRC','/home/claude/work/sprites'); O=os.environ.get('OUT','/home/claude/work/repo/apps/mobile/assets/aili'); Q=int(os.environ.get('Q','60')); Z=float(os.environ.get('Z','1'))
# 播完接哪一段、从第几秒接（None：画的时候记下来的）
NEXT={'idle':None,'run':None,'start':('run',0),'arrive':('idle',None),'stop':('idle',None),'bye':('idle',None),'oops':('idle',None),'hi':('idle',None),'look':('idle',None)}
for i in range(1,5): NEXT['start_%d'%i]=('start',24/60); NEXT['bye_%d'%i]=('bye',26/60)
# 站着的时候要播，跳过开头从跑步接过来的部分（秒）
STAND={'arrive':.20,'oops':.92}
# 地面往后走的速度（米/秒，按每一帧支撑脚实际往后蹬的速度量出来的）；星球照这个速度转，脚就不会打滑
RUN=2.94
SPEED={'start':[(0,0),(.033,.9),(.067,1.9),(.10,2.5),(.133,2.75),(.20,2.95),(1.1,RUN)],'stop':[(0,RUN),(.10,2.2),(.167,1.75),(.333,1.5),(.467,1.35),(.633,1.0),(.767,.70),(.867,.40),(.967,.10),(1.03,0)]}
SPEED['oops']=SPEED['stop']
def enc(im): b=io.BytesIO(); im.save(b,'WEBP',quality=Q,alpha_quality=80 if Z==1 else 50,method=6,exact=False); return b.getvalue()
def small(j):
    """缩小；缩完边缘外面会留一圈几乎看不见的透明度，很占体积，收干净"""
    a=np.asarray(j.convert('RGBa').resize((round(j.width*Z),round(j.height*Z)),Image.LANCZOS).convert('RGBA')).copy(); a[...,3][a[...,3]<8]=0; a[...,3][a[...,3]>247]=255; return Image.fromarray(a)
def leave():
    """待机每 0.1 秒：这一刻起跑、挥手用几号开头，头和身子差得最少（播放器会把上半身斜着对齐一次，这里也算上）"""
    f=os.path.join(S,'leave.json'); return json.load(open(f)) if os.path.exists(f) else ''
def pack(n):
    d=f'{S}/{n}'; m=json.load(open(d+'/meta.json')); K=m['K']; W,H,FX,FY,PH=(v*K for v in (320,420,160,372,272)); T=m['ticks']; I=[plug(Image.open('%s/%04d.png'%(d,t))) for t in T]; B=[i.getbbox() for i in I]
    x0=max(0,min(b[0] for b in B)-2)//2*2; y0=max(0,min(b[1] for b in B)-2)//2*2; x1=min(I[0].width,max(b[2] for b in B)+2); y1=min(I[0].height,max(b[3] for b in B)+2); x1-=(x1-x0)%2; y1-=(y1-y0)%2
    J=[i.crop((x0,y0,x1,y1)) for i in I]
    if Z!=1: J=[small(j) for j in J]
    with ThreadPoolExecutor(2) as ex: E=list(ex.map(enc,J))
    b=n.split('_')[0]; nx=NEXT[n]; at=0 if nx is None else m['at'] if nx[1] is None else nx[1]
    G=np.array(m['feet']); lift=lambda c: np.maximum(0,G[:,c])/1.655*PH*Z; sh=np.stack([(G[:,0]*K-x0)*Z,(G[:,1]*K-y0)*Z,lift(2),(G[:,5]*K-x0)*Z,(G[:,6]*K-y0)*Z,lift(7)],1).round().astype(int)
    v=[round(RUN/1.655,3)] if n=='run' else [round(float(x)/1.655,3) for x in np.interp(np.arange(0,m['total'],2)/60,[k for k,_ in SPEED[b]],[x for _,x in SPEED[b]])] if b in SPEED else []
    while len(v)>2 and v[-1]==v[-2]: v.pop()
    h=dict(fps=60,loop=n in('idle','run'),w=J[0].width,h=J[0].height,fx=round((FX-x0)*Z,2),fy=round((FY-y0)*Z,2),ph=round(PH*Z,2),next=nx and nx[0],at=round(at,4),total=m['total'],t=T,feet=sh.reshape(-1).tolist(),lean=((G[:,10]*K-FX)*Z).round().astype(int).tolist(),**({'v':v,'vr':30} if v else {}),**({'stand':STAND[n]} if n in STAND else {}),**({'leave':leave()} if n=='idle' else {}),sizes=[len(e) for e in E]); h=json.dumps(h,separators=(',',':')).encode()
    os.makedirs(O,exist_ok=True); open(f'{O}/{n}.bin','wb').write(struct.pack('<I',len(h))+h+b''.join(E)); s=sum(map(len,E)); print(n,m['total'],'格',len(T),'帧',J[0].size,'%.2f MB'%(s/1048576),'%.1f KB/帧'%(s/len(E)/1024),'接',nx and nx[0],round(at,3),flush=True); return s
if __name__=='__main__': print('%.1f MB'%(sum(pack(n) for n in (sys.argv[1:] or NEXT))/1048576))
