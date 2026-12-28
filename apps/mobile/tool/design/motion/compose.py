"""动作合成：骨盆/脊柱/头用角度曲线，手臂和腿用两段反解（脚踩死在地上），再加滞后和跟随。输出每帧局部四元数。"""
import numpy as np, json, sys
sys.path.insert(0,'/home/claude/work/3d/build')
from scipy.interpolate import PchipInterpolator; from scipy.spatial.transform import Rotation as Ro
from bvh import BONES, PAR, retarget
FPS=60
def restpos():
    import os; os.chdir('/home/claude/work/3d/build'); from rigkit import GLB, Rig
    g=GLB('aili.vrm'); R=Rig(g); hb=g.j['extensions']['VRMC_vrm']['humanoid']['humanBones']; return {k:R.M[v['node']][:3,3].copy() for k,v in hb.items()}
try: RP={k:np.array(v) for k,v in json.load(open('/home/claude/work/3d/motion/rest.json')).items()}
except Exception: RP=restpos(); json.dump({k:v.tolist() for k,v in RP.items()},open('/home/claude/work/3d/motion/rest.json','w'))
OFF={b:RP[b]-(RP[PAR[b]] if PAR[b] else 0) for b in BONES}
def nrm(v): return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-9)
def K(t,*kv):
    """关键点曲线：K(t,(秒,值),...)，值可为向量"""
    T=np.array([k for k,_ in kv],float); V=np.array([np.atleast_1d(v) for _,v in kv],float); T=np.r_[T[0]-1,T,T[-1]+1]; V=np.vstack([V[:1],V,V[-1:]]); o=PchipInterpolator(T,V,axis=0)(np.clip(t,T[0],T[-1])); return o[:,0] if o.shape[1]==1 else o
def follow(x,f=2.2,z=.55,dt=1/FPS):
    """二阶跟随：慢半拍、有一点过冲，用来做末端滞后"""
    x=np.asarray(x,float); y=x.copy(); v=np.zeros_like(x[0]); w=2*np.pi*f
    for i in range(1,len(x)):
        p=y[i-1].copy() if np.ndim(y[i-1]) else y[i-1]
        for _ in range(4): a=w*w*(x[i]-p)-2*z*w*v; v=v+a*dt/4; p=p+v*dt/4
        y[i]=p
    return y
def noise(t,seed,f=.35,per=None):
    r=np.random.default_rng(seed); o=0
    for k in range(1,5):
        fr=(round(f*k*per)/per if per else f*k); o=o+np.sin(2*np.pi*fr*t+r.uniform(0,6.28))*r.uniform(.4,1)/k
    return o/1.6
def E(x=0,y=0,z=0,n=None):
    a=np.broadcast_arrays(*[np.atleast_1d(np.asarray(v,float)) for v in (x,y,z)]); 
    if n and len(a[0])==1: a=[np.repeat(v,n) for v in a]
    return Ro.from_euler('YXZ',np.stack([a[1],a[0],a[2]],1),degrees=True).as_matrix()
def basis(a,h): a=nrm(a); h=nrm(h-(h*a).sum(-1,keepdims=True)*a); return np.stack([a,h,np.cross(a,h)],-1)
class Clip:
    def __init__(s,dur,fps=FPS): s.n=int(round(dur*fps)); s.t=np.arange(s.n)/fps; s.L={b:np.broadcast_to(np.eye(3),(s.n,3,3)).copy() for b in BONES}; s.root=np.tile(RP['hips'],(s.n,1)); s.fing={k:np.zeros((s.n,6)) for k in 'LR'}; s.exp={}; s.gaze=np.zeros((s.n,2)); s.dur=dur; s.foot={}
    def fk(s,upto=None):
        W={};P={}
        for b in BONES:
            p=PAR[b]
            if p is None: W[b]=s.L[b]; P[b]=s.root
            else: W[b]=W[p]@s.L[b]; P[b]=P[p]+(W[p]@OFF[b])
        s.W=W; s.P=P; return W,P
    def two(s,side,kind,target,pole,rot=None):
        """两段反解。kind: arm/leg；target: 手腕/脚踝世界坐标；pole: 肘/膝朝向"""
        a,b,c=(side+'UpperArm',side+'LowerArm',side+'Hand') if kind=='arm' else (side+'UpperLeg',side+'LowerLeg',side+'Foot'); s.fk(); o=s.P[a]; l1,l2=np.linalg.norm(OFF[b]),np.linalg.norm(OFF[c]); d=target-o; D=np.linalg.norm(d,axis=1,keepdims=True); m=(l1+l2)*.9985; D2=np.clip(D,abs(l1-l2)*1.02,m); u=nrm(d); pl=nrm(pole-(pole*u).sum(1,keepdims=True)*u); ca=np.clip((l1*l1+D2*D2-l2*l2)/(2*l1*D2),-1,1); sa=np.sqrt(1-ca*ca); up=nrm(u*ca+pl*sa); lo=nrm(o+u*D2-(o+up*l1))
        r0=np.array([1.,0,0]) if (kind=='arm' and side=='left') else np.array([-1.,0,0]) if kind=='arm' else np.array([0,-1.,0]); h0=np.array([0,-1.,0]) if (kind=='arm' and side=='left') else np.array([0,1.,0]) if kind=='arm' else np.array([1.,0,0]); h=np.cross(up,lo); h=np.where(np.linalg.norm(h,axis=1,keepdims=True)>.02,h,np.cross(pl,u)*(-1)); hf=np.cross(up,lo) ; hp=np.cross(u,-pl) ; hh=nrm(np.where(np.linalg.norm(hf,axis=1,keepdims=True)>.02,hf,hp)); B0=basis(r0[None],h0[None])[0]; Wa=basis(up,hh)@B0.T; Wb=basis(lo,hh)@B0.T; pa=s.W[PAR[a]]; s.L[a]=np.swapaxes(pa,1,2)@Wa; s.L[b]=np.swapaxes(Wa,1,2)@Wb
        if rot is not None: s.L[c]=np.swapaxes(Wb,1,2)@rot
        s.fk(); return s
    def hand(s,side,finger,palm):
        """手掌朝向：finger 指尖方向，palm 掌心方向（世界坐标）→ 旋转矩阵"""
        f0=np.array([1.,0,0]) if side=='left' else np.array([-1.,0,0]); B0=basis(f0[None],np.array([[0,-1.,0]]))[0]; return basis(np.broadcast_to(finger,(s.n,3)).astype(float),np.broadcast_to(palm,(s.n,3)).astype(float))@B0.T
    def plant(s,side,x,z,yaw,heel=0,lift=0,pole=None):
        """脚踩在地上：x/z 脚踝位置，yaw 外八，heel 抬跟角度，lift 离地"""
        n=s.n; k=1 if side=='left' else -1; f=side+'Foot'; toe=side+'Toes'; b=lambda v: np.broadcast_to(np.asarray(v,float),(n,)).copy(); x,z,yaw,heel,lift=map(b,(x,z,yaw,heel,lift)); Ry=E(0,yaw*k,0,n); Rf=Ry@E(heel,0,0,n); ball=OFF[toe]; base=np.stack([x,np.zeros(n)+RP[f][1],z],1); piv=base+(Ry@ball); ank=piv-(Rf@ball); ank[:,1]+=lift; pol=(Ry@np.array([k*.10,0,1.])) if pole is None else np.broadcast_to(pole,(n,3)); s.two(side,'leg',ank,pol,Rf); s.L[toe]=E(-heel*.85,0,0,n); s.fk(); return s
    def fingers(s,side,curl,thumb=None,spread=0):
        k=side[0].upper(); c=np.asarray(curl,float); c=np.broadcast_to(c if c.ndim==2 else (np.tile(c,(s.n,1)) if c.ndim==1 and len(c)==4 else np.repeat(np.atleast_1d(c)[:,None],4,1)),(s.n,4)); s.fing[k][:,1:5]=c; s.fing[k][:,0]=np.mean(c,1)*.7 if thumb is None else thumb; s.fing[k][:,5]=spread
    def e(s,name,v): s.exp[name]=np.broadcast_to(np.asarray(v,float),(s.n,)).copy()
    def save(s,name,step=2,loop=False,meta=None):
        s.fk(); q=np.stack([Ro.from_matrix(s.L[b]).as_quat() for b in BONES],1)
        for i in range(1,s.n): f=(q[i]*q[i-1]).sum(-1,keepdims=True)<0; q[i]=np.where(f,-q[i],q[i])
        sl=slice(None,None,step); o=dict(name=name,fps=FPS/step,n=len(q[sl]),loop=loop,bones=BONES,q=q[sl].round(4).reshape(-1).tolist(),root=(s.root[sl]/RP['hips'][1]).round(5).reshape(-1).tolist(),L=s.fing['L'][sl].round(2).reshape(-1).tolist(),R=s.fing['R'][sl].round(2).reshape(-1).tolist(),exp={k:v[sl].round(3).tolist() for k,v in s.exp.items()},gaze=s.gaze[sl].round(2).reshape(-1).tolist()); o.update(meta or {})
        json.dump(o,open('/home/claude/work/3d/motion/clips/%s.json'%name,'w'),separators=(',',':')); print(name,'%.2fs'%(s.n/FPS),o['n'],'frames')
    def slide(s):
        """自检：脚踩地时有没有滑"""
        return {sd:np.ptp(s.P[sd+'Foot'][:,[0,2]],axis=0).round(4).tolist() for sd in ('left','right')}
import os; os.makedirs('/home/claude/work/3d/motion/clips',exist_ok=True)
