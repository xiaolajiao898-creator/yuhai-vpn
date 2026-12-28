# ------------------------------------------------------------------ 麻花辫（第十一轮，照着最早那张原图）
# 从耳垂正下方出来，搭过锁骨，贴着前胸垂下去。上粗下细；三股扁的头发轮流从外往里压，正面看是一个个「V」。
# 这一段全部用成品坐标（头放大之后），最后用 pre() 换回去。
import os
P_=lambda k,d: float(os.environ.get('BR_'+k,d))                       # 调参用
WT,WE=P_('WT',.057),P_('WE',.040); PITCH=P_('PITCH',2.35)              # 顶上多宽、扎头发那里多宽、转一圈有几个宽
YE,TL=P_('YE',1.192),P_('TL',.100)                                    # 发圈的高度、发尾多长
brng=np.random.default_rng(23)
# ---- 贴图：横的绕着一股头发走一圈（正面在 1/4 处），竖的跟着编的节拍走，0 是外沿、0.5 压到中间、再往下钻到别人底下
def strandtex(W=256,H=512,seed=3):
    r=np.random.default_rng(seed); v,u=np.mgrid[0:H,0:W]; v=v/H; u=u/W; base=np.array([74,50,41.]); c=np.ones((H,W,3))*base; k=np.zeros((H,W)); hl=np.zeros((H,W))
    for q in range(130):                                              # 一根根发丝
        x=r.uniform(0,1); a=r.normal(0,1); w=r.uniform(.003,.012); wob=.012*np.sin(2*np.pi*(v+r.uniform()))+.005*np.sin(4*np.pi*(v+r.uniform())); d=(u-x-wob+.5)%1-.5; m=np.exp(-(d/w)**2); k+=m*a
        top,ln=r.normal(.27,.045),r.uniform(.07,.16); hl+=m*np.exp(-((v-top)/ln)**4)*r.uniform(.2,1)
    k=np.tanh(k*.8); c*=(1+.19*k)[...,None]; soft=np.exp(-((v-.27)/.15)**2); face=np.exp(-((u-.25)/.10)**2); c+=((np.clip(hl,0,1.1)*.55+soft*.30)*face)[...,None]*np.array([60,47,39.])
    under=np.exp(-((v-.76)/.225)**4); edge=np.exp(-((np.abs(u-.25)-.25)/.060)**2); c*=(1-.62*under)[...,None]*(1-.42*edge)[...,None]; return Image.fromarray(c.clip(0,255).astype(np.uint8))
def tailtex(W=256,H=512,seed=5):
    r=np.random.default_rng(seed); v,u=np.mgrid[0:H,0:W]; v=v/H; u=u/W; c=np.ones((H,W,3))*np.array([72,49,40.]); k=np.zeros((H,W)); hl=np.zeros((H,W))
    for q in range(110):
        x=r.uniform(0,1); a=r.normal(0,1); w=r.uniform(.004,.013); d=(u-x-.012*np.sin(3*v+r.uniform(0,6))+.5)%1-.5; m=np.exp(-(d/w)**2); k+=m*a; top,ln=r.normal(.33,.045),r.uniform(.05,.12); hl+=m*np.exp(-((v-top)/ln)**4)*r.uniform(.3,1)
    c*=(1+.15*np.tanh(k*.8))[...,None]; c+=((np.clip(hl,0,1.1)*.70+np.exp(-((v-.33)/.13)**2)*.35)*np.exp(-((u-.25)/.14)**2))[...,None]*np.array([60,47,39.]); c*=(1-.42*np.exp(-(v/.07)**2))[...,None]; return Image.fromarray(c.clip(0,255).astype(np.uint8))
hm=j['materials'][hairmat]; hx=hm['extensions']['VRMC_materials_mtoon']
def hairlike(name,tex): return material(name,tex,tuple(hx['shadeColorFactor']),.0008,like='Hair_00_HAIR')
braidmat=hairlike('Braid_HAIR',strandtex()); tailmat=hairlike('Tail_HAIR',tailtex())
def tietex():
    im=Image.new('RGB',(32,64),(30,60,90)); d=ImageDraw.Draw(im); d.rectangle((0,27,32,36),fill=(176,214,72)); return im
tie=material('Tie_CLOTH',tietex(),(.5,.6,.72),.0007)
# ---- 衣服和领子合在一起：辫子贴着它走
CS=Surf(np.vstack([Ps,pc]),np.vstack([Is,Ic+len(Ps)]))
def lay(x,y,z,gap):
    """离衣服近的时候推到刚好贴着（隔 gap），够远就不动"""
    p=np.array([x,y,z],float)
    for _ in range(3):
        q,k,dist=CS.nearest(p); n=CS.n[k]; n=n if n[2]>-.2 or n[1]>.3 else -n; h=float((p-q)@n)
        if h<gap: p=p+n*(gap-h)
    return p
def route(side,seed):
    r=np.random.default_rng(seed); x0,y0,z0=G0; dx=r.uniform(-.0015,.0015)
    K=[(x0-.001,y0+.006,z0-.002),(x0+.002,y0-.020,z0+.002),(x0+.005,1.346,-.008),(x0+.005,1.318,.012),(x0+.004,1.290,.042),(x0+.003+dx,1.258,.074),(x0+.001+dx,1.224,.104),(x0-.002+dx,YE,.126)]
    C=[]
    for i,(x,y,z) in enumerate(K):
        g=.30*lerp(WT,WE,i/(len(K)-1))+.0015; p=lay(side*x,y,z,g) if i>2 else np.array([side*x,y,z])
        if i>4:                                                       # 前胸：从正面打一条线，正好搭在布面上
            h=CS.ray((side*x,y,1.),(0,0,-1.)); n=CS.n[h[1]]; p=np.array([side*x,y,h[0][2]+g/max(.55,abs(n[2]))])
        C.append(p)
    return catmull(C,150)
def braid(side,C):
    n=len(C); sl=arclen(C); L=sl[-1]; t=sl/L; q=np.array([CS.nearest(p)[0] for p in C]); out=norm(C-q); up0=np.stack([0*t+side*.92,0*t+.05,0*t+.40],1); ref=norm(up0*(1-smooth(.10,.42,t))[:,None]+out*smooth(.10,.42,t)[:,None]); 
    for _ in range(10): ref[1:-1]=norm(ref[:-2]+ref[1:-1]*2+ref[2:])
    T_,N,B=frames(C,ref); W=lerp(WT,WE,t**1.15)*(1+.10*np.exp(-(t/.07)**2)); pinch=1-.42*smooth(.945,1,t); W=W*pinch
    ph=2*np.pi*np.r_[0,np.cumsum(np.diff(sl)/((W/pinch)[1:]*PITCH))]+(0 if side>0 else 1.1); W1=W
    st=[]
    for i in range(3):
        a=ph+i*2*np.pi/3; j1=brng.uniform(-.05,.05,6); wob=1+np.interp(t,np.linspace(0,1,6),j1)
        c=C+B*(.272*W*np.sin(a))[:,None]-N*(.125*W*np.sin(2*a))[:,None]; nn=norm(N+B*(.95*np.sin(a))[:,None]); st.append((c,nn,.258*W*wob,.150*W*wob,(a-np.pi/2)/np.pi))
    order=np.argsort([-x[0][0,2] for x in st])                      # 起点从前到后
    for rank,i in enumerate(order):
        c,nn,wa,wb,va=st[i]; c,nn,wa,wb,va,off=section(side,c,nn,wa,wb,va,rank,60+i); _,n1,b1=frames(c,nn); K_=len(c); p,I,uv=tube(c,n1,b1,wa,wb,14); ring=np.minimum(np.arange(len(p))//15,K_-1); ring[-2]=0; ring[-1]=K_-1
        add(pre(p),normals(p,I),np.stack([uv[:,0],va[ring]],1),[bw(side,sl[r-off]) if r>=off else [('J_Bip_C_Head',1)] for r in ring],I,braidmat,'Braid')
    end=C[-1]; dn=norm(C[-1]-C[-5]); r0=W[-1]*.5
    # 发圈
    zz=np.linspace(-.0065,.0065,13); q=np.stack([end+dn*z for z in zz]); _,n2,b2=frames(q,N[-1]); rr=r0*1.02+.0022*np.abs(np.sin(np.linspace(0,2*np.pi,13)))+.0008; p,I,uv=tube(q,n2,b2,rr*1.10,rr*.92,18); add(pre(p),normals(p,I),uv,[bw(side,L)]*len(p),I,tie,'Tie')
    # 发尾：一把收口的软毛，梢上分几绺，长短不齐
    dd=norm(dn*.45+np.array([side*.03,-1,.02])*.75); BB=norm(B[-1]-dd*(B[-1]@dd)); NN=np.cross(BB,dd); NN=NN if NN[2]>0 else -NN; locks=[(0,0)]+[(k*2*np.pi/6+.3,.55) for k in range(6)]+[(k*2*np.pi/7,1.0) for k in range(7)]
    for k,(a,rho) in enumerate(locks):
        u=np.linspace(0,1,20); ln=TL*(brng.uniform(.88,1.0) if rho<.9 else brng.uniform(.68,.93)); R=(r0*.55+.0135*np.sin(np.pi*np.clip(u/.88,0,1))**.9)*(1-.50*u**2.2); o=(BB*math.cos(a)+NN*(.70*math.sin(a)))*rho; c=end+dn*.004+np.outer(u*ln,dd)+o*R[:,None]+np.outer(u**2.6,BB*(math.cos(a)*rho*.006+side*.004)+NN*.003)
        c[:,2]+=.006*np.sin(np.pi*u); w=(.0082 if rho<.9 else .0068)*np.clip(np.sin(np.pi*np.clip(.20+u*.80,0,1)),0,1)**.75*(1-.25*u)+.0003; _,n3,b3=frames(c,norm(NN+o*.9)); p,I,uv=tube(c,n3,b3,w*1.15,w*.72,9)
        add(pre(p),normals(p,I),np.stack([(uv[:,0]+.13*k)%1 if False else uv[:,0],.02+.96*uv[:,1]],1),[bw(side,L+.012+v*ln) for v in uv[:,1]],I,tailmat,'Tail')
    return L
HCf=PIV+(HC-PIV)*HEAD; HAf=HA*HEAD
def section(side,c,nn,wa,wb,va,rank,seed):
    """辫子的一股往上接到头皮：rank 0 前、1 中、2 后。返回接好的中线、朝向、宽、厚、贴图竖坐标、离辫子起点多远"""
    r=np.random.default_rng(seed); g1=norm((np.array([side*G0[0],G0[1],G0[2]])-HCf)/HAf); s0=norm(np.array([[side*.93,-.16,.30],[side*.98,-.02,-.02],[side*.90,-.22,-.40]][rank])); m=22; u=np.linspace(0,1,m); U=slerp(s0,g1,u*.93); lift=-.0125+.0165*smooth(0,.80,u); E=HCf+U*(HAf+lift[:,None]); En=norm(U/HAf)
    k0=7; q=np.vstack([E,c[k0:]]); n=np.vstack([En,nn[k0:]]); A=np.r_[lerp(.003,.0150,smooth(0,.55,u))*lerp(1,wa[k0]/.0150,smooth(.55,1,u)),wa[k0:]]; B_=np.r_[lerp(.0022,wb[k0],smooth(.45,1,u)),wb[k0:]]; vt=va[k0]+((.12-va[k0]+.5)%1-.5); V=np.r_[vt+(va[k0]-vt)*smooth(.62,1,u)-.10*(1-u),va[k0:]]
    for _ in range(26): lo,hi=m-9,m+12; q[lo:hi]=(q[lo-1:hi-1]+2*q[lo:hi]+q[lo+1:hi+1])/4; n[lo:hi]=norm(n[lo-1:hi-1]+2*n[lo:hi]+n[lo+1:hi+1]); A[lo:hi]=(A[lo-1:hi-1]+2*A[lo:hi]+A[lo+1:hi+1])/4; B_[lo:hi]=(B_[lo-1:hi-1]+2*B_[lo:hi]+B_[lo+1:hi+1])/4
    return q,n,A,B_,V,m-k0
BJ={}
def braidbones(side):
    tag='L' if side>0 else 'R'; C,L=BJ[side]; s=arclen(C); ks=np.linspace(0,L,8); names=[]
    for i,q in enumerate(ks): nm='J_Sec_Braid%s%d'%(tag,i); R.bone(nm,'J_Bip_C_Head',pre([np.interp(q,s,C[:,a]) for a in range(3)])); names.append(nm)
    dn=norm(C[-1]-C[-5]); R.bone('J_Sec_Braid%s8'%tag,'J_Bip_C_Head',pre(C[-1]+norm(dn*.45+np.array([0,-1,.02])*.75)*TL)); return names,ks
NB={}
def bw(side,q):
    names,ks=NB[side]; ws=[]; d=.40*(ks[1]-ks[0])
    for i in range(len(ks)):
        a=1.0 if i==0 else float(np.clip((q-ks[i]+d)/(2*d),0,1)); b=0.0 if i==len(ks)-1 else float(np.clip((q-ks[i+1]+d)/(2*d),0,1)); ws.append(a-b)
    hw=float(1-smooth(.012,.034,q)); out=[(n,w*(1-hw)) for n,w in zip(names,ws)]
    if hw>0: out.append(('J_Bip_C_Head',hw))
    return out
# 收拢处：垫一小团头发，不露空
def knob(side):
    c0=np.array([side*(G0[0]-.014),G0[1]+.010,G0[2]-.004]); ax=norm(np.array([side*.12,-.9,.25])); c=np.stack([c0+ax*z for z in np.linspace(-.026,.022,12)]); w=.0190*np.sin(np.pi*np.linspace(.12,.90,12))**.6; _,n,b=frames(c,[side,0,.3]); p,I,uv=tube(c,n,b,w*1.10,w*.80,16); add(pre(p),normals(p,I),np.stack([.3+.3*uv[:,0],.35+.35*uv[:,1]],1),[[('J_Bip_C_Head',1)]]*len(p),I,hairmat,'Bun')
for sd in (1,-1):
    C=route(sd,40+sd); BJ[sd]=(C,arclen(C)[-1]); NB[sd]=braidbones(sd); knob(sd); print('辫子',sd,'长 %.3f'%braid(sd,C),'发圈',C[-1].round(3))
