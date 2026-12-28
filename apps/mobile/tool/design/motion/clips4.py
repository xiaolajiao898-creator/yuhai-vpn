"""起跑、刹停：真人动捕（CMU 16_55 从走到跑、16_57 跑到停），头尾和跑步循环、站姿对上；另存一个「手从身体两侧绕」的过渡姿势。"""
from clips3 import *
from scipy.spatial.transform import Slerp
from scipy.ndimage import gaussian_filter1d
def cap(name,a=0,b=None,sm=0):
    Q,root,f=retarget('/home/claude/work/3d/cmu/data/%03d/%s.bvh'%(int(name.split('_')[0]),name),60); s=slice(int(a*60),None if b is None else int(b*60)); L={k:Ro.from_quat(v[s]).as_matrix() for k,v in Q.items()}; return L,root[s]
def toclip(L,root,face=None):
    """转成原地动作：去掉前进，只留身体起伏；朝向归零；脚贴地"""
    n=len(root); c=Clip(n/60); c.n=n; c.t=np.arange(n)/60; H=RP['hips'][1]
    for b in BONES: c.L[b]=L[b].copy()
    yaw=np.unwrap(np.arctan2(c.L['hips'][:,0,2],c.L['hips'][:,2,2])); yaw=np.degrees(gaussian_filter1d(yaw,14,mode='nearest')); c.L['hips']=E(0,-yaw,0,n)@c.L['hips']
    xz=root[:,[0,2]]; lo=np.stack([gaussian_filter1d(xz[:,i],16,mode='nearest') for i in (0,1)],1); d=xz-lo; ang=np.radians(-yaw); d=np.stack([d[:,0]*np.cos(ang)+d[:,1]*np.sin(ang),-d[:,0]*np.sin(ang)+d[:,1]*np.cos(ang)],1)
    c.root=np.c_[d[:,0]*H*.8,root[:,1]*H,d[:,1]*H*.8]; c.fk(); low=np.minimum(np.minimum(c.P['leftToes'][:,1],c.P['rightToes'][:,1])-RP['leftToes'][1],np.minimum(c.P['leftFoot'][:,1],c.P['rightFoot'][:,1])-RP['leftFoot'][1]); return c,low
def headup(c,tgt,k=1.):
    c.fk(); up=c.W['upperChest']; rel=np.swapaxes(up,1,2)@tgt; rv=Ro.from_matrix(rel).as_rotvec(); c.L['neck']=Ro.from_rotvec(rv*.45).as_matrix(); c.fk(); c.L['head']=np.swapaxes(c.W['neck'],1,2)@tgt
def qs(M): return Ro.from_matrix(M).as_quat()
def mix(A,B,w):
    """逐帧混合两组旋转；w=0 用 A，1 用 B"""
    a,b=qs(A),qs(B); s=(a*b).sum(-1,keepdims=True); b=np.where(s<0,-b,b); w=np.asarray(w)[:,None]; q=a*(1-w)+b*w; return Ro.from_quat(q/np.linalg.norm(q,axis=1,keepdims=True)).as_matrix()
def dist(A,i,B,j,leg=2.0):
    d=0
    for b in BONES:
        if b in('head','neck'): continue
        w=leg if ('Leg' in b or 'Foot' in b) else 1.0
        d+=w*(1-abs((qs(A[b][i][None])[0]*qs(B[b][j][None])[0]).sum()))
    return d
def look(name):
    L,r=cap(name); c,low=toclip(L,r); return c,low,r
def warp(L,root,a,b,n):
    """取动捕的 a..b 帧，重采样成 n 帧（只改快慢）"""
    x=np.linspace(a,b,n); T=np.arange(len(root)); o={k:Slerp(T,Ro.from_matrix(v))(x).as_matrix() for k,v in L.items()}; return o,np.stack([np.interp(x,T,root[:,i]) for i in range(3)],1)
def ease(n,a,b): x=np.clip((np.arange(n)-a)/max(1,(b-a)),0,1); return x*x*(3-2*x)
def fistmix(c,k):
    """k: 0 放松，1 松松地握拳"""
    k=np.asarray(k,float)
    for s in ('left','right'): c.fingers(s,np.array([18,22,26,30.])*(1-k)[:,None]+np.array([52,60,64,66.])*k[:,None],thumb=15*(1-k)+34*k,spread=1.2*(1-k))
def wristcalm(c,k=.35):
    for s in ('left','right'): v=Ro.from_matrix(c.L[s+'Hand']).as_rotvec(); c.L[s+'Hand']=Ro.from_rotvec(v*k).as_matrix()
def armsoff(c,deg=7):
    """动捕的人比她瘦，手臂往外让一点，手不会插进衣服"""
    n=c.n; deg=np.broadcast_to(np.asarray(deg,float),(n,))
    for s,k in (('left',1),('right',-1)): c.fk(); W=c.W[s+'Shoulder']; T=c.W['upperChest']; ax=T@np.array([0,0,1.]); Rw=Ro.from_rotvec(ax*np.radians(k*deg)[:,None]).as_matrix(); c.L[s+'UpperArm']=np.swapaxes(W,1,2)@Rw@W@c.L[s+'UpperArm']
def ground(c,w=9):
    """每一刻最低的那只脚不穿进地面，也不无故悬空：支撑期贴地，腾空期保留"""
    from scipy.ndimage import minimum_filter1d
    c.fk(); f=np.minimum.reduce([c.P['leftToes'][:,1]-RP['leftToes'][1],c.P['rightToes'][:,1]-RP['rightToes'][1],c.P['leftFoot'][:,1]-RP['leftFoot'][1],c.P['rightFoot'][:,1]-RP['rightFoot'][1]]); m=gaussian_filter1d(minimum_filter1d(f,31,mode='nearest'),w,mode='nearest'); c.root[:,1]-=m; return f-m
def go():
    """起跑：身体先往前倒，一步蹬出去，三步进入跑步节奏"""
    L,r=cap('16_56'); n=66; L,r=warp(L,r,5,79,n); c,_=toclip(L,r); R=run(); m=R.n
    w=ease(n,n-16,n-1)                                              # 结尾和跑步循环的第 0 帧完全对上
    back=(np.arange(n)-n)%m
    for b in BONES: c.L[b]=mix(c.L[b],R.L[b][back],w)
    armsoff(c,6*(1-w)); wristcalm(c); ground(c); c.root=c.root*(1-w)[:,None]+R.root[back]*w[:,None]
    t=np.arange(n)/60; tg=E(5-2*w,0,0,n); hc=c.L['head'].copy(); nc=c.L['neck'].copy(); headup(c,tg); c.L['head']=mix(c.L['head'],R.L['head'][back],w); c.L['neck']=mix(c.L['neck'],R.L['neck'][back],w)
    fistmix(c,ease(n,6,34)); 
    for k in ('smile','joy','A','eyefun'): c.e(k,ease(n,0,40)*R.exp[k][back]+(1-ease(n,0,40))*(.45 if k=='smile' else 0))
    blinks(c,[.20]); c.exp['blink']=c.exp['blink']; return c
def halt():
    """刹停：从跑步第 0 帧接上，三步收住，站稳，手自然垂下"""
    L,r=cap('16_08'); n0,n1=27,104; n=74; L,r=warp(L,r,n0,n1,n); c,_=toclip(L,r); R=run(); m=R.n; w=ease(n,0,16); i=np.arange(n)%m
    for b in BONES: c.L[b]=mix(R.L[b][i],c.L[b],w)
    armsoff(c,7*w); wristcalm(c); ground(c); c.root=R.root[i]*(1-w)[:,None]+c.root*w[:,None]
    # 收尾：站成待机的站姿，手垂在两侧
    S=Clip(n/60); S.n=n; S.t=np.arange(n)/60; S.L={b:np.broadcast_to(np.eye(3),(n,3,3)).copy() for b in BONES}; S.root=np.tile(RP['hips'],(n,1)); stance(S,-.9*np.ones(n)); S.plant('left',.100,-.010,10); S.plant('right',-.100,-.018,10); hang(S,'left'); hang(S,'right'); S.fk()
    e=ease(n,n-34,n-1)
    for b in BONES: c.L[b]=mix(c.L[b],S.L[b],e)
    c.root=c.root*(1-e)[:,None]+S.root*e[:,None]; ground(c,5)
    hd=headup; tg=E(4+3*np.sin(np.pi*ease(n,4,50)),0,0,n); h0,n0_=c.L['head'].copy(),c.L['neck'].copy(); headup(c,tg); c.L['head']=mix(R.L['head'][i],c.L['head'],w); c.L['neck']=mix(R.L['neck'][i],c.L['neck'],w); c.L['head']=mix(c.L['head'],S.L['head'],e); c.L['neck']=mix(c.L['neck'],S.L['neck'],e)
    fistmix(c,1-ease(n,8,46)); q=ease(n,0,40)
    for k in ('smile','joy','A','eyefun'): c.e(k,(1-q)*R.exp[k][i]+q*(.45 if k=='smile' else 0))
    c.exp['O']=.28*np.exp(-((np.arange(n)-34)/11.)**2); blinks(c,[.50]); return c
def via():
    """过渡姿势：两手在身体两侧、离开衣服一点"""
    c=Clip(.1); stance(c,0); c.plant('left',.1,-.01,10); c.plant('right',-.1,-.018,10); hang(c,'left',out=.40,fwd=.02); hang(c,'right',out=.40,fwd=.02); c.fingers('left',np.array([22,26,30,34.])); c.fingers('right',np.array([22,26,30,34.])); return c
def report(c,nm):
    c.fk(); f=np.minimum.reduce([c.P['leftToes'][:,1]-RP['leftToes'][1],c.P['rightToes'][:,1]-RP['rightToes'][1]]); W=np.stack([Ro.from_matrix(c.L[b]).as_quat() for b in BONES],1); av=[2*np.degrees(np.arccos(np.clip(np.abs((W[i]*W[i-1]).sum(-1)),0,1)))*60 for i in range(1,c.n)]; av=np.array(av); j=np.unravel_index(av.argmax(),av.shape); print(nm,'%.2fs'%(c.n/60),'脚离地 %.3f~%.3f'%(f.min(),f.max()),'最快关节 %s %.0f°/s @%d'%(BONES[j[1]],av.max(),j[0]))
if __name__=='__main__':
    for f in (go,halt,via): c=f(); report(c,f.__name__); c.save(f.__name__)
