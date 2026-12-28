from clips1 import *
def fromcap(name,a,b,fps=60):
    Q,root,f=retarget('/home/claude/work/3d/cmu/data/%03d/%s.bvh'%(int(name.split('_')[0]),name),fps); s=slice(int(a*f),int(b*f)); return {k:v[s] for k,v in Q.items()},root[s],f
def run():
    """跑步循环：真人数据（CMU 35_22），找一个完整步态周期首尾融合，头保持稳定看向前方"""
    Q,root,f=fromcap('35_22',0,1.42); M=np.stack([Q[b] for b in BONES if b not in('head','neck')],1); best=None
    for a in range(2,24):
        for p in range(36,54):
            if a+p+6>=len(M): continue
            d=sum((1-np.abs((M[a+k]*M[a+p+k]).sum(-1))).mean() for k in range(6)); 
            if best is None or d<best[0]: best=(d,a,p)
    _,a,p=best; print('步态周期 %.2fs 误差 %.4f'%(p/60,best[0])); c=Clip(p/60); n=c.n; from scipy.spatial.transform import Slerp
    w=np.clip((np.arange(n)-(n-14))/14,0,1); w=w*w*(3-2*w)
    for b in BONES:
        q0=Q[b][a:a+n]; q1=Q[b][a-n+np.arange(n)] if a-n>=0 else np.stack([Q[b][max(a-n+i,0)] for i in range(n)]); o=np.empty_like(q0)
        for i in range(n): x,y=q0[i],q1[i]; y=y if (x@y)>0 else -y; o[i]=nrm(x*(1-w[i])+y*w[i])
        c.L[b]=Ro.from_quat(o).as_matrix()
    r=root[a:a+n].copy(); d=(root[a+n]-root[a]); r-=np.outer(np.arange(n)/n,d); r[:,[0,2]]-=r[:,[0,2]].mean(0); H=RP['hips'][1]; c.root=np.c_[r[:,0]*H*.8,r[:,1]*H*1.0+.012,r[:,2]*H*.8]
    yaw=np.degrees(np.arctan2(c.L['hips'][:,0,2],c.L['hips'][:,2,2])).mean(); c.L['hips']=E(0,-yaw,0,n)@c.L['hips']; c.fk(); lo=min(c.P['leftToes'][:,1].min(),c.P['rightToes'][:,1].min()); c.root[:,1]-=lo-RP['leftToes'][1]
    c.fk(); up=c.W['upperChest']; ph=np.arange(n)/n*2*np.pi; tgt=E(3+1.6*np.sin(2*ph+.4),3*np.sin(ph),2.0*np.sin(ph+.6),n); rel=np.swapaxes(up,1,2)@tgt; rv=Ro.from_matrix(rel).as_rotvec(); c.L['neck']=Ro.from_rotvec(rv*.45).as_matrix(); c.fk(); c.L['head']=np.swapaxes(c.W['neck'],1,2)@tgt
    # 手肘收紧一点、握松拳
    for s,k in (('left',1),('right',-1)): c.L[s+'Hand']=E(0,0,0,n); c.L[s+'Hand']=Ro.from_rotvec(np.tile([0,0,-k*.10],(n,1))).as_matrix(); c.fingers(s,np.array([52,60,64,66.]),thumb=34,spread=0)
    c.e('smile',.35); c.e('joy',.30+.12*np.sin(2*ph)); c.e('A',.10+.08*np.maximum(0,np.sin(2*ph+1))); c.e('eyefun',.05); return c
def armarc(c,sd,wr_pts,pole_pts,fin_pts,palm_pts,lagf=0):
    """手腕走关键点（相对肩的位置，单位=臂长），肘朝向、指尖方向、掌心方向都给关键点"""
    c.fk(); sh=c.P[sd+'UpperArm']; L=.434; g=lambda pts: K(c.t,*pts); w=g(wr_pts); w=follow(w,lagf,.72) if lagf else w; tgt=sh+w*L; c.two(sd,'arm',tgt,g(pole_pts)); c.two(sd,'arm',tgt,g(pole_pts),c.hand(sd,nrm(g(fin_pts)),nrm(g(palm_pts))))
HL=lambda k:([k*.15,-.945,.12],[k*.45,0,-1.],[-k*.04,-1,.12],[-k*1.,-.05,-.38])      # 下垂：手腕、肘向、指尖、掌心
def cheer(dur=3.0):
    """连上了：蹲一下蓄力 → 跳起双手举高 → 落地屈膝缓冲 → 双拳收到胸前开心地晃 → 放下"""
    c=Clip(dur); t=c.t; n=c.n; g=9.8; T0,T1=.40,.86; air=(t>T0)&(t<T1); tt=t-T0; vy=g*(T1-T0)/2; jump=np.where(air,vy*tt-g*tt*tt/2,0)*.82
    crouch=K(t,(0,.0),(.25,.085),(.33,.070),(.405,-.018),(.86,-.010),(1.00,.078),(1.24,.004),(1.40,.016),(1.62,.002),(1.80,.014),(2.02,.002),(2.3,.0),(3,0)); w=K(t,(0,-.75),(.25,0),(1.05,0),(1.3,.35),(1.62,-.35),(1.95,.30),(2.3,-.3),(2.8,-.75)); stance(c,follow(w,2.2,.8)); breathe(c,3,.6); c.root[:,1]+=jump-crouch; c.root[:,2]-=.35*crouch
    lean=K(t,(0,0),(.25,17),(.42,-7),(.62,-10),(.88,-2),(1.02,13),(1.28,-3),(1.6,0),(3,0)); mul(c,'hips',E(lean*.42,0,0,n)); mul(c,'spine',E(lean*.24,0,0,n)); mul(c,'chest',E(lean*.24,0,0,n)); mul(c,'upperChest',E(lean*.12,0,0,n)); hd=follow(lean,2.6,.6); mul(c,'neck',E(-hd*.35,0,0,n)); mul(c,'head',E(-hd*.55-3*SM(.3,.55,t)*(1-SM(1.0,1.3,t)),0,follow(w,2.0,.6)*-5,n))
    tuck=K(t,(0,0),(.40,0),(.60,.20),(.74,.13),(.86,0),(3,0)); tl=follow(K(t,(0,0),(.38,0),(.60,1),(.84,.5),(1.1,-.2),(1.4,0),(3,0)),3.2,.7); mul(c,'hips',E(0,0,-4.5*tl,n)); mul(c,'chest',E(0,0,2.5*tl,n)); mul(c,'head',E(0,0,7*tl,n)); hl=K(t,(0,0),(.20,2),(.36,30),(.42,34),(.60,30),(.82,12),(.88,0),(3,0))
    for s,k in (('left',1),('right',-1)): c.plant(s,k*.088,(-.018 if k>0 else -.030)-tuck*.80*(1 if k>0 else .42),12,heel=hl*(1.15 if k>0 else .85),lift=np.where(air,jump,0)+tuck*(1 if k>0 else .40))
    for s,k in (('left',1),('right',-1)):
        h=HL(k); mul(c,s+'Shoulder',E(0,0,k*K(t,(0,0),(.25,-3),(.55,20),(.95,17),(1.35,5),(3,0)),n)); o=.03 if k>0 else 0
        armarc(c,s,[(0,h[0]),(.24+o,[k*.34,-.80,-.42]),(.40+o,[k*.42,-.42,.55]),(.56+o,[k*.40,.86,.18]),(.80+o,[k*.46,.84,.10]),(1.04+o,[k*.52,.62,.22]),(1.30+o,[k*.05,-.10,.62]),(1.46+o,[k*.05,-.03,.62]),(1.62+o,[k*.05,-.12,.62]),(1.79+o,[k*.05,-.03,.62]),(1.96+o,[k*.05,-.12,.62]),(2.20,[k*.06,-.10,.60]),(2.72,h[0]),(3,h[0])],
            [(0,h[1]),(.24,[k*.4,.2,-1]),(.42,[k*.8,-.5,-.3]),(.56,[k*1.,-.35,-.25]),(1.02,[k*1.,-.4,-.2]),(1.3,[k*.75,-1,-.1]),(2.2,[k*.75,-1,-.1]),(2.72,h[1])],
            [(0,h[2]),(.24,[k*.1,-.9,-.5]),(.42,[k*.2,-.1,1]),(.56,[k*.16,1,.05]),(1.02,[k*.22,1,.1]),(1.3,[-k*.32,1,.15]),(2.2,[-k*.32,1,.15]),(2.72,h[2])],
            [(0,h[3]),(.24,[-k*1,0,-.2]),(.42,[-k*.8,-.6,0]),(.56,[-k*.25,0,1]),(1.02,[-k*.25,0,1]),(1.3,[-k*.9,-.1,-.45]),(2.2,[-k*.9,-.1,-.45]),(2.72,h[3])])
        op=SM(.36,.54,t)*(1-SM(1.05,1.28,t)); fs=SM(1.10,1.32,t)*(1-SM(2.2,2.6,t)); base=np.array([16,20,24,28.]); c.fingers(s,base*(1-op-fs)[:,None]+np.array([2,1,2,5.])*op[:,None]+np.array([66,72,74,74.])*fs[:,None],thumb=14*(1-op-fs)-10*op+40*fs,spread=1.5+8*op-1.5*fs)
    j=SM(.32,.5,t)*(1-SM(2.45,2.85,t)); ey=SM(.40,.56,t)*(1-SM(1.95,2.15,t)); c.e('smile',.45*(1-j)); c.e('joy',.95*j); c.e('A',.35*SM(.38,.5,t)*(1-SM(1.0,1.3,t))); c.e('eyejoy',ey); c.e('browjoy',.6*j); c.e('browfun',.2*(1-j)); blinks(c,[2.55]); return c
def bye(dur=3.2):
    """断开：轻轻点头欠身 → 小幅度摆手说下次见 → 放下"""
    c=Clip(dur); t=c.t; n=c.n; w=follow(K(t,(0,-.78),(.3,-.5),(.9,.15),(2.2,.2),(3.0,-.78)),1.7,.8); stance(c,w); breathe(c,3.2,.9); bow=follow(K(t,(0,0),(.12,-1.5),(.58,15),(.80,15),(1.22,0),(3.2,0)),2.3,.85); mul(c,'hips',E(bow*.30,0,0,n)); mul(c,'spine',E(bow*.34,0,0,n)); mul(c,'chest',E(bow*.36,0,0,n)); mul(c,'neck',E(bow*.42,0,0,n)); c.root[:,2]-=.0011*bow
    v=SM(.85,1.25,t)*(1-SM(2.25,2.75,t)); osc=np.where((t>1.18)&(t<2.4),np.sin(2*np.pi*(t-1.18)*2.3),0)*SM(1.18,1.4,t)*(1-SM(2.0,2.4,t)); osc=follow(osc,5,.8); lagw=follow(osc,3.2,.45); mul(c,'chest',E(0,1.5*v,1.3*v,n)); mul(c,'head',E(1.5*v,-2.5*follow(v,2,.8),-6.5*follow(v,1.8,.7)-1.2*osc,n)); c.plant('left',.088,-.018,13); c.plant('right',-.088,-.030,12); 
    hang(c,'left',fwd=.10+.10*np.clip(bow/15,0,1)); k=-1; h=HL(k); a=lambda o: [k*.44+.055*o,-.10,.60]; c.fk(); sh=c.P['rightUpperArm']; q=np.clip(follow(v,2.6,.8),0,1.04)[:,None]; hg=np.stack([np.zeros(n)+k*.15,-.945*np.ones(n),.12+.16*np.clip(bow/15,0,1)],1); tp=np.stack([k*.42+.060*osc,-.045*np.ones(n),.56*np.ones(n)],1); md=np.array([k*.40,-.62,.52]); qq=np.clip(q,0,1); wst=sh+((1-qq)**2*hg+2*qq*(1-qq)*md+qq*qq*tp)*.434; pol=(1-qq)*np.array(h[1])+qq*np.array([k*.62,-1.,-.25]); c.two('right','arm',wst,pol); fd=nrm((1-qq)*np.array(h[2])+qq*np.stack([k*.12+.30*lagw,np.ones(n),.10*np.ones(n)],1)); pd=nrm((1-qq)*np.array(h[3])+qq*np.array([k*.10,.02,1.])); c.two('right','arm',wst,pol,c.hand('right',fd,pd)); base=np.array([16,20,24,28.]); c.fingers('right',base*(1-qq)+np.array([6,6,9,14.])*qq,thumb=14*(1-qq[:,0])-2*qq[:,0],spread=1.5+4*qq[:,0]); c.fingers('left',base,thumb=14,spread=1.5)
    blinks(c,[.42,2.6],.17); j=SM(.9,1.2,t)*(1-SM(2.4,2.9,t)); c.e('smile',.38+.3*j); c.e('eyefun',.15*j); c.e('browsad',.16*SM(.2,.5,t)*(1-SM(2.6,3,t))); c.e('A',.22*np.maximum(0,np.sin(2*np.pi*(t-1.15)*2.8))*((t>1.15)&(t<1.95))); c.gaze[:,1]=-.45*bow; return c
def oops(dur=3.4):
    """没连上：愣一下 → 手摸后脑勺、耸肩、歪头不好意思 → 放下，点一下头表示再试"""
    c=Clip(dur); t=c.t; n=c.n; w=follow(K(t,(0,-.78),(.16,-.9),(.6,.5),(2.4,.6),(3.1,-.78)),1.8,.8); stance(c,w); breathe(c,3.4,.9); st=K(t,(0,0),(.10,1),(.32,.2),(.5,0),(3.4,0)); c.root[:,1]+=.010*st; up=follow(SM(.34,.78,t)*(1-SM(2.35,2.85,t)),2.6,.8); mul(c,'spine',E(-3*st+1.5*up,0,-1.5*up,n)); mul(c,'chest',E(-3*st+2.0*up,-3*up,-2.2*up,n)); mul(c,'neck',E(-4*st+4*up,3*up,3*up,n)); mul(c,'head',E(-5*st+5.5*up,5*up,8.5*up,n)); nod=K(t,(0,0),(2.6,0),(2.82,7),(3.06,-1),(3.3,0)); mul(c,'head',E(nod,0,0,n)); c.plant('left',.088,-.018,13); c.plant('right',-.088,-.030,12,heel=K(t,(0,0),(.4,0),(.8,10),(2.4,10),(2.9,0)))
    hang(c,'left',out=.13+.05*up,fwd=.10+.05*up); mul(c,'leftShoulder',E(0,0,9*up,n)); k=-1; mul(c,'rightShoulder',E(0,-6*up,-15*up,n)); c.fk(); H=c.P['head']; W=c.W['head']; scr=follow(np.where((t>.85)&(t<2.2),np.sin(2*np.pi*(t-.85)*3.4),0)*SM(.85,1.0,t)*(1-SM(1.95,2.2,t)),6,.8); hp=H+(W@np.array([-.118,.118,-.062]))+(W@np.array([0,1.,0]))*(.013*scr)[:,None]; sh=c.P['rightUpperArm']; h=HL(k); hg=sh+np.array(h[0])*.434; q=np.clip(up,0,1)[:,None]; md=sh+np.array([k*.62,-.25,.62])*.434; tgt=(1-q)**2*hg+2*q*(1-q)*md+q*q*hp; pol=(1-q)*np.array(h[1])+q*np.array([k*1.0,.10,.35]); c.two('right','arm',tgt,pol); fd=nrm((1-q)*np.array(h[2])+q*(W@np.array([.62,.50,-.62]))); pd=nrm((1-q)*np.array(h[3])+q*(W@np.array([.70,-.30,.55]))); c.two('right','arm',tgt,pol,c.hand('right',fd,pd)); b=np.array([16,20,24,28.]); c.fingers('right',b*(1-q)+(np.array([30,34,38,44.])+8*scr[:,None])*q,thumb=14+8*q[:,0],spread=1.5+2*q[:,0]); c.fingers('left',b+6*up[:,None],thumb=16,spread=1.5)
    e=SM(.02,.12,t)*(1-SM(.38,.6,t)); f=SM(.5,.8,t)*(1-SM(2.5,3.0,t)); c.e('wide',.75*e); c.e('browup',.8*e); c.e('O',.35*e); c.e('small',.3*e); c.e('browsad',.75*f); c.e('smile',.40*(1-e)*(1-f)+.55*f); c.e('E',.18*f); c.e('eyefun',.2*f); blinks(c,[.42,1.55,2.7]); c.gaze[:,0]=K(t,(0,0),(.5,0),(.8,11),(1.35,12),(1.6,-3),(2.4,0),(3.4,0)); c.gaze[:,1]=K(t,(0,0),(.7,6),(1.35,6),(1.6,0),(3.4,0)); return c
def think(dur=5.0):
    """检测中（循环）：一手托下巴、一手托肘，眼睛看来看去，食指轻点"""
    c=Clip(dur); t=c.t; n=c.n; per=dur; w=.62+.06*noise(t,2,.3,per); stance(c,w); breathe(c,dur/2,.9); wv=np.sin(2*np.pi*t/per); yy=follow(np.tile(K(t,(0,8),(1.3,8),(1.7,-7),(3.2,-7),(3.6,8),(5,8)),3),1.9,.9)[n:2*n]; mul(c,'chest',E(2,-3,1,n)); mul(c,'neck',E(3,-2+.3*yy,-2,n)); mul(c,'head',E(4+noise(t,8,.4,per)*.6,.6*yy,-5+.8*wv,n)); c.plant('left',.088,-.018,13); c.plant('right',-.092,.012,20,heel=0)
    c.fk(); H=c.P['head']; W=c.W['head']; C=c.W['upperChest']; ps=c.P['upperChest']; tap=np.maximum(0,np.sin(2*np.pi*t*8/per))**3
    lt=ps+(C@np.array([-.075,-.105,.165])); c.two('left','arm',lt,np.tile([.65,-.75,.1],(n,1))); c.two('left','arm',lt,np.tile([.65,-.75,.1],(n,1)),c.hand('left',C@np.array([-1.,.12,.18]),C@np.array([.05,1.,-.25]))); c.fingers('left',np.array([26,30,34,38.]),thumb=12,spread=1)
    rt=H+(W@np.array([-.052,-.128,.118])); mul(c,'rightShoulder',E(0,-4,-4,n)); c.two('right','arm',rt,np.tile([-.35,-1.,.20],(n,1))); c.two('right','arm',rt,np.tile([-.35,-1.,.20],(n,1)),c.hand('right',W@np.array([.42,.88,-.04]),W@np.array([.30,.05,-.95]))); c.fingers('right',np.stack([30-14*tap,66+0*t,72+0*t,74+0*t],1),thumb=6,spread=1)
    c.e('smile',.22); c.e('small',.25); c.e('browup',.18+.12*wv); blinks(c,[.9,2.45,4.3]); c.gaze[:,0]=np.clip(yy*1.5,-13,13)*1.0; c.gaze[:,1]=-3; return c
def point(dur=3.4):
    """介绍：手掌向上往旁边一引，看过去再看回来"""
    c=Clip(dur); t=c.t; n=c.n; v=follow(SM(.20,.68,t)*(1-SM(2.35,2.9,t)),2.4,.78); w=follow(K(t,(0,-.78),(.25,-.9),(.7,.6),(2.4,.6),(3.1,-.78)),1.8,.8); stance(c,w); breathe(c,3.4,.9); mul(c,'spine',E(0,6*v,0,n)); mul(c,'chest',E(-1.5*v,7*v,1.5*v,n)); mul(c,'upperChest',E(0,4*v,0,n)); lk=follow(SM(.15,.5,t)*(1-SM(1.35,1.7,t)),2.4,.85); mul(c,'neck',E(0,9*lk-6*v,2*v,n)); mul(c,'head',E(1*lk,13*lk-8*v,-4*v,n)); c.gaze[:,0]=14*lk; c.plant('left',.092,-.012,20); c.plant('right',-.088,-.030,12,heel=8*v); hang(c,'right'); k=1; h=HL(k); mul(c,'leftShoulder',E(0,0,5*v,n))
    armarc(c,'left',[(0,h[0]),(.20,[k*.16,-.93,-.02]),(.42,[k*.36,-.55,.58]),(.74,[k*.74,-.10,.52]),(1.0,[k*.72,-.13,.53]),(2.35,[k*.72,-.14,.52]),(2.9,h[0]),(3.4,h[0])],[(0,h[1]),(.5,[k*.35,-1,-.4]),(2.3,[k*.35,-1,-.4]),(2.9,h[1])],[(0,h[2]),(.42,[k*.3,-.4,1]),(.78,[k*1,.30,.42]),(2.35,[k*1,.26,.42]),(2.9,h[2])],[(0,h[3]),(.42,[-k*.6,.7,.3]),(.78,[-k*.20,1,.30]),(2.35,[-k*.20,1,.30]),(2.9,h[3])],3.4); b=np.array([16,20,24,28.]); f=follow(v,2.4,.5)[:,None]; c.fingers('left',b*(1-f)+np.array([4,8,14,20.])*f,thumb=14*(1-f[:,0])-6*f[:,0],spread=1.5+2.5*f[:,0]); c.fingers('right',b,thumb=14,spread=1.5); blinks(c,[.16,1.42,2.75]); j=SM(.4,.7,t)*(1-SM(2.5,3,t)); c.e('smile',.42+.1*j); c.e('joy',.35*j); c.e('browfun',.2*j); c.e('A',.22*np.maximum(0,np.sin(2*np.pi*(t-.7)*3))*((t>.7)&(t<1.9))); return c
if __name__=='__main__':
    for f in (run,cheer,bye,oops,think,point): c=f(); c.save(f.__name__,loop=f in(run,think))
