"""CMU 动捕 BVH → VRM 归一化骨架（局部四元数）。真人数据只取动作，不改原文件。"""
import numpy as np, json, sys, os
sys.path.insert(0,'/home/claude/work/3d/build')
MAP=[('hips','Hips',None),('spine','LowerBack','hips'),('chest','Spine','spine'),('upperChest','Spine1','chest'),('neck','Neck1','upperChest'),('head','Head','neck')]
for s,S in (('left','Left'),('right','Right')):
    MAP+=[(s+'Shoulder',S+'Shoulder','upperChest'),(s+'UpperArm',S+'Arm',s+'Shoulder'),(s+'LowerArm',S+'ForeArm',s+'UpperArm'),(s+'Hand',S+'Hand',s+'LowerArm'),(s+'UpperLeg',S+'UpLeg','hips'),(s+'LowerLeg',S+'Leg',s+'UpperLeg'),(s+'Foot',S+'Foot',s+'LowerLeg'),(s+'Toes',S+'ToeBase',s+'Foot')]
BONES=[m[0] for m in MAP]; PAR={m[0]:m[2] for m in MAP}
def rx(a): c,s=np.cos(a),np.sin(a); o,z=np.ones_like(a),np.zeros_like(a); return np.stack([o,z,z,z,c,-s,z,s,c],-1).reshape(*a.shape,3,3)
def ry(a): c,s=np.cos(a),np.sin(a); o,z=np.ones_like(a),np.zeros_like(a); return np.stack([c,z,s,z,o,z,-s,z,c],-1).reshape(*a.shape,3,3)
def rz(a): c,s=np.cos(a),np.sin(a); o,z=np.ones_like(a),np.zeros_like(a); return np.stack([c,-s,z,s,c,z,z,z,o],-1).reshape(*a.shape,3,3)
AX={'X':rx,'Y':ry,'Z':rz}
def m2q(m):
    from scipy.spatial.transform import Rotation as R; q=R.from_matrix(m.reshape(-1,3,3)).as_quat().reshape(*m.shape[:-2],4)
    for i in range(1,len(q)): f=(q[i]*q[i-1]).sum(-1,keepdims=True)<0; q[i]=np.where(f,-q[i],q[i])
    return q
def q2m(q):
    from scipy.spatial.transform import Rotation as R; return R.from_quat(q.reshape(-1,4)).as_matrix().reshape(*q.shape[:-1],3,3)
def load(path):
    T=open(path,errors='ignore').read().split('MOTION'); L=T[0].split('\n'); J=[]; st=[]
    for l in L:
        w=l.split()
        if not w: continue
        if w[0] in('ROOT','JOINT'): J.append(dict(n=w[1],p=st[-1] if st else -1,ch=[],off=None)); cur=len(J)-1
        elif w[0]=='End': cur=-9
        elif w[0]=='{': st.append(cur)
        elif w[0]=='}': st.pop()
        elif w[0]=='OFFSET' and st[-1]>=0: J[st[-1]]['off']=np.array(w[1:4],float)
        elif w[0]=='CHANNELS': J[st[-1]]['ch']=w[2:]
    M=T[1].strip().split('\n'); n=int(M[0].split()[1]); dt=float(M[1].split()[2]); D=np.array([[float(x) for x in r.split()] for r in M[2:2+n]]); return J,D,dt
def world(J,D):
    k=0; Rw={}; Pw={}
    for i,j in enumerate(J):
        R=np.broadcast_to(np.eye(3),(len(D),3,3)); t=np.broadcast_to(j['off'],(len(D),3)).copy()
        for c in j['ch']:
            v=D[:,k]; k+=1
            if 'position' in c: t['XYZ'.index(c[0])*0+slice(None).stop if False else (slice(None),'XYZ'.index(c[0]))]=v
            else: R=R@AX[c[0]](np.radians(v))
        if j['p']<0: Rw[i]=R; Pw[i]=t
        else: Rw[i]=Rw[j['p']]@R; Pw[i]=Pw[j['p']]+(Rw[j['p']]@t[...,None])[...,0]
    return Rw,Pw
def retarget(path,fps=60):
    J,D,dt=load(path); ix={j['n']:i for i,j in enumerate(J)}; Rw,Pw=world(J,D); st=max(1,round(1/fps/dt)); W={}
    for b,s,_ in MAP: W[b]=Rw[ix[s]][1:]@np.linalg.inv(Rw[ix[s]][0])
    tpose_h=Pw[ix['Hips']][0][1]-min(Pw[ix['LeftToeBase']][0][1],Pw[ix['RightToeBase']][0][1]); root=Pw[ix['Hips']][1:]
    from scipy.ndimage import gaussian_filter1d
    Q={}
    for b,_,p in MAP: loc=W[b] if p is None else np.linalg.inv(W[p])@W[b]; q=m2q(loc); q=gaussian_filter1d(q,2.2,axis=0); Q[b]=(q/np.linalg.norm(q,axis=1,keepdims=True))[::st]
    root=gaussian_filter1d(root,2.2,axis=0)[::st]; return Q,root/tpose_h,1/(dt*st)
def dump(path,out,fps=60,a=0,b=None):
    Q,root,f=retarget(path,fps); s=slice(int(a*f),None if b is None else int(b*f)); json.dump(dict(fps=f,n=len(root[s]),bones=BONES,q=np.stack([Q[b][s] for b in BONES],1).round(5).reshape(-1).tolist(),root=root[s].round(5).reshape(-1).tolist()),open(out,'w')); return len(root[s])/f
if __name__=='__main__':
    os.makedirs('raw',exist_ok=True)
    for r,_,fs in os.walk('/home/claude/work/3d/cmu/data'):
        for f in sorted(fs): print(f,'%.1fs'%dump(os.path.join(r,f),'raw/'+f[:-4]+'.json',30))
