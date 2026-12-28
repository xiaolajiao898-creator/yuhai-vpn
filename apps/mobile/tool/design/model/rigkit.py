"""骨骼、蒙皮、曲线扫掠、射线：造人物要用的小工具"""
from glb import *
import math
def q2m(q):
    x,y,z,w=q; return np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],[2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],[2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
def m2q(m):
    t=np.trace(m)
    if t>0: s=math.sqrt(t+1)*2; q=[(m[2,1]-m[1,2])/s,(m[0,2]-m[2,0])/s,(m[1,0]-m[0,1])/s,s/4]
    else:
        i=int(np.argmax(np.diag(m))); a,b=(i+1)%3,(i+2)%3; s=math.sqrt(1+m[i,i]-m[a,a]-m[b,b])*2; q=[0]*4; q[i]=s/4; q[a]=(m[a,i]+m[i,a])/s; q[b]=(m[b,i]+m[i,b])/s; q[3]=(m[b,a]-m[a,b])/s
    q=np.array(q); return q/np.linalg.norm(q)
class Rig:
    def __init__(s,g):
        s.g=g; s.refresh()
    def refresh(s):
        s.M={}; s.parent={}
        def go(i,P):
            n=s.g.j['nodes'][i]; m=np.eye(4); m[:3,:3]=q2m(n.get('rotation',[0,0,0,1])); m[:3,3]=n.get('translation',[0,0,0]); s.M[i]=P@m
            for c in n.get('children',[]): s.parent[c]=i; go(c,s.M[i])
        for i in s.g.j['scenes'][0]['nodes']: go(i,np.eye(4))
        s.name={n.get('name'):i for i,n in enumerate(s.g.j['nodes'])}
    def pos(s,n): return s.M[s.name[n]][:3,3].copy()
    def bone(s,name,parent,world):
        p=s.name[parent] if isinstance(parent,str) else parent; T=np.eye(4); T[:3,3]=world; L=np.linalg.inv(s.M[p])@T
        s.g.j['nodes'].append(dict(name=name,translation=L[:3,3].tolist(),rotation=m2q(L[:3,:3]).tolist())); k=len(s.g.j['nodes'])-1
        s.g.j['nodes'][p].setdefault('children',[]).append(k); s.M[k]=T; s.name[name]=k; s.parent[k]=p; return k
def smooth(a,b,x): t=np.clip((np.asarray(x,float)-a)/(b-a),0,1); return t*t*(3-2*t)
def lerp(a,b,t): return a+(b-a)*t
def norm(v): v=np.asarray(v,float); return v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-12)
def catmull(P,n):
    P=np.asarray(P,float); Q=np.vstack([2*P[0]-P[1],P,2*P[-1]-P[-2]]); out=[]
    m=len(P)-1; ts=np.linspace(0,m,n*8); 
    for t in ts:
        i=min(int(t),m-1); u=t-i; a,b,c,d=Q[i],Q[i+1],Q[i+2],Q[i+3]
        out.append(.5*((2*b)+(-a+c)*u+(2*a-5*b+4*c-d)*u*u+(-a+3*b-3*c+d)*u**3))
    return resample(np.array(out),n)
def arclen(C): return np.r_[0,np.cumsum(np.linalg.norm(np.diff(C,axis=0),axis=1))]
def resample(C,n):
    s=arclen(C); q=np.linspace(0,s[-1],n); return np.stack([np.interp(q,s,C[:,k]) for k in range(3)],1)
def frames(C,up):
    """每点一个 (T,N,B)；N 尽量靠近 up（可给每点一个 up）"""
    T=norm(np.gradient(C,axis=0)); U=np.broadcast_to(np.asarray(up,float),C.shape); N=norm(U-(U*T).sum(1,keepdims=True)*T); B=np.cross(T,N); return T,N,B
def tube(C,N,B,a,b,seg,cap=True):
    """沿 C 扫一个椭圆截面。a:B 方向半径 b:N 方向半径（可逐点）"""
    n=len(C); a=np.broadcast_to(a,(n,)); b=np.broadcast_to(b,(n,)); th=np.linspace(0,2*np.pi,seg+1)
    P=(C[:,None]+B[:,None]*(a[:,None]*np.cos(th))[...,None]+N[:,None]*(b[:,None]*np.sin(th))[...,None]).reshape(-1,3)
    I=[]
    for i in range(n-1):
        for k in range(seg):
            q=i*(seg+1)+k; r=q+seg+1; I+=[[q,q+1,r],[q+1,r+1,r]]
    u=np.tile(np.linspace(0,1,seg+1),n); v=np.repeat(np.linspace(0,1,n),seg+1)
    if cap:
        for e,flip in ((0,1),(n-1,0)):
            c=len(P); P=np.vstack([P,C[e]]); u=np.r_[u,.5]; v=np.r_[v,e/(n-1)]
            for k in range(seg):
                q=e*(seg+1)+k; I.append([c,q+1,q] if flip else [c,q,q+1])
    return P,np.array(I),np.stack([u,v],1)
def grid(P,flip=False):
    """P: (rows,cols,3) → 三角面"""
    r,c=P.shape[:2]; I=[]
    for i in range(r-1):
        for k in range(c-1):
            q=i*c+k; a=[[q,q+1,q+c],[q+1,q+c+1,q+c]]; I+= [t[::-1] for t in a] if flip else a
    return np.array(I)
def normals(P,I,weld=True):
    F=np.cross(P[I[:,1]]-P[I[:,0]],P[I[:,2]]-P[I[:,0]]); N=np.zeros_like(P); [np.add.at(N,I[:,k],F) for k in range(3)]
    if weld:
        _,inv=np.unique(P.round(5),axis=0,return_inverse=True); inv=inv.ravel(); S=np.zeros((inv.max()+1,3)); np.add.at(S,inv,N); N=S[inv]
    return norm(N)
class Surf:
    """三角网格的射线和最近点"""
    def __init__(s,P,I): s.P=P; s.I=I; s.A,s.B,s.C=P[I[:,0]],P[I[:,1]],P[I[:,2]]; s.e1=s.B-s.A; s.e2=s.C-s.A; s.n=norm(np.cross(s.e1,s.e2))
    def ray(s,o,d):
        d=np.asarray(d,float); h=np.cross(d,s.e2); a=(s.e1*h).sum(1); ok=abs(a)>1e-12; f=np.where(ok,1/np.where(ok,a,1),0); S=np.asarray(o,float)-s.A; u=f*(S*h).sum(1); q=np.cross(S,s.e1); v=f*(q@d); t=f*(s.e2*q).sum(1)
        m=ok&(u>=-1e-6)&(v>=-1e-6)&(u+v<=1+1e-6)&(t>1e-6)
        if not m.any(): return None
        k=np.where(m)[0][np.argmin(t[m])]; return np.asarray(o)+d*t[k],k,float(t[k])
    def nearest(s,p):
        # 逐三角形最近点（面数少，直接算）
        ab,ac,ap=s.e1,s.e2,p-s.A; d1,d2=(ab*ap).sum(1),(ac*ap).sum(1); d00,d01,d11=(ab*ab).sum(1),(ab*ac).sum(1),(ac*ac).sum(1); den=np.maximum(d00*d11-d01*d01,1e-18)
        v=(d11*d1-d01*d2)/den; w=(d00*d2-d01*d1)/den; ins=(v>=0)&(w>=0)&(v+w<=1); Q=s.A+ab*v[:,None]+ac*w[:,None]
        def seg(a,e): t=np.clip(((p-a)*e).sum(1)/np.maximum((e*e).sum(1),1e-18),0,1); return a+e*t[:,None]
        c=np.stack([seg(s.A,ab),seg(s.A,ac),seg(s.B,s.C-s.B)]); dd=((c-p)**2).sum(2); kk=dd.argmin(0); E=c[kk,np.arange(len(kk))]; R=np.where(ins[:,None],Q,E); D=((R-p)**2).sum(1); k=int(D.argmin()); return R[k],k,math.sqrt(D[k])
