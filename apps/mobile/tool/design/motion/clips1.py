from compose import *
SM=lambda a,b,x: np.clip((x-a)/(b-a),0,1)**2*(3-2*np.clip((x-a)/(b-a),0,1))
def stance(c,w,extra=None):
    """站姿：w ∈[-1,1] 重心在哪条腿（+1 = 她的左腿）。骨盆横移、骨盆倾斜、脊柱反向、头回正。"""
    n=c.n; w=np.broadcast_to(np.asarray(w,float),(n,)); c.root[:,0]=w*.030; c.root[:,1]=RP['hips'][1]-.010-.006*(1-np.abs(w)); c.root[:,2]=RP['hips'][2]+.006
    # 重心在左腿：左胯高、右胯低 → 绕 Z 正转
    c.L['hips']=E(2.0,-3.0*w,3.6*w,n); c.L['spine']=E(-1.0,1.0*w,-2.2*w,n); c.L['chest']=E(-1.5,1.8*w,-2.3*w,n); c.L['upperChest']=E(-.5,1.2*w,-1.4*w,n); c.L['neck']=E(4,-.4*w,.6*w,n); c.L['head']=E(-3.5,-.6*w,1.2*w,n)
def mul(c,b,R): c.L[b]=c.L[b]@R
def breathe(c,per,amp=1.0,ph=0):
    b=np.sin(2*np.pi*c.t/per+ph); b2=np.sin(2*np.pi*c.t/per+ph-.55); n=c.n; mul(c,'chest',E(-1.1*amp*b,0,0,n)); mul(c,'upperChest',E(-1.2*amp*b,0,0,n)); mul(c,'neck',E(.7*amp*b2,0,0,n)); mul(c,'head',E(.8*amp*b2,0,0,n)); c.root[:,1]+=.0016*amp*b; return b
def hang(c,side,out=.13,fwd=.10,bend=.965,lag=None,pal=(0,0,0)):
    """自然下垂的手臂：肘微弯，手心朝大腿，随身体晃动慢半拍"""
    k=1 if side=='left' else -1; c.fk(); sh=c.P[side+'UpperArm']; W=c.W['upperChest']; L=np.linalg.norm(OFF[side+'LowerArm'])+np.linalg.norm(OFF[side+'Hand']); d=nrm(np.stack([np.zeros(c.n)+k*np.asarray(out),-np.ones(c.n),np.zeros(c.n)+np.asarray(fwd)],1)); tw=(W@np.array([0,0,1.])); d2=nrm(d*.72+(W@np.array([k*.13,-1,.08]))*.28); tgt=sh+d2*L*np.asarray(bend).reshape(-1,1) if np.ndim(bend) else sh+d2*L*bend; tgt=follow(tgt,1.9,.62) if lag is None else tgt; pole=np.stack([np.zeros(c.n)+k*.45,np.zeros(c.n),-np.ones(c.n)],1); c.two(side,'arm',tgt,pole); fore=nrm(tgt-c.P[side+'LowerArm']); f=nrm(fore+np.array([-k*.05,-.05,.10])); palm=nrm(np.array([-k*1.0,-.05,-.38])+np.array(pal)); R=c.hand(side,f,np.broadcast_to(palm,(c.n,3))); c.two(side,'arm',tgt,pole,R)
def blinks(c,ts,w=.13):
    b=np.zeros(c.n)
    for q in ts: x=(c.t-q)/w; b=np.maximum(b,np.clip(1.15-np.abs(x)*1.35,0,1))
    c.e('blink',b)
def idle(dur=8.0):
    c=Clip(dur); t=c.t; per=dur; w=K(t,(0,-.78),(2.9,-.74),(4.15,.72),(6.7,.70),(7.95,-.78)); w=follow(np.r_[w,w,w],1.6,.8)[c.n:2*c.n]; stance(c,w); breathe(c,dur/2)
    yw=K(t,(0,2),(1.0,4),(1.35,-9),(2.7,-11),(3.1,2),(5.0,3),(5.35,12),(6.4,13),(6.85,2),(8,2)); pt=K(t,(0,0),(1.35,-1.5),(2.7,-1),(3.1,1),(5.35,-2),(6.4,-2.5),(6.85,0),(8,0)); hy=follow(np.r_[yw,yw,yw],2.0,.9)[c.n:2*c.n]; hp=follow(np.r_[pt,pt,pt],2.0,.9)[c.n:2*c.n]; n=c.n
    mul(c,'neck',E(hp*.35,hy*.35,0,n)); mul(c,'head',E(hp*.65+noise(t,3,.3,per)*.5,hy*.65+noise(t,4,.25,per)*.8,noise(t,5,.2,per)*.7+hy*.10,n)); mul(c,'upperChest',E(0,hy*.13,0,n)); c.gaze[:,0]=np.clip((yw-hy)*1.5,-16,16); c.gaze[:,1]=(pt-hp)*1.0
    c.plant('left',.088,-.018+.0*t,13); c.plant('right',-.088,-.030,12); hang(c,'left'); hang(c,'right')
    for s in ('left','right'): c.fingers(s,[16+2*np.sin(2*np.pi*t/dur+i*.5) for i in range(1)][0] if False else np.stack([14+4*i+1.5*np.sin(2*np.pi*t/dur*2+i*.6) for i in range(4)],1),thumb=14,spread=1.5)
    blinks(c,[1.18,3.3,5.2,5.45,7.4]); c.e('smile',.42+.10*np.sin(2*np.pi*t/dur)); c.e('browfun',.25); c.e('eyefun',.10); return c
def wave(dur=3.6):
    """招手：先沉一下 → 肘带着手起来 → 前臂摆三下（手腕晚一点）→ 手放下，身体回正"""
    c=Clip(dur); t=c.t; n=c.n; w=K(t,(0,-.78),(.22,-.62),(.62,.62),(2.55,.66),(3.35,-.78)); w=follow(w,1.8,.8); stance(c,w); b=breathe(c,3.6,.8)
    up=K(t,(0,0),(.18,-.05),(.66,1.04),(.84,1.0),(2.40,1.0),(3.10,0)); dip=K(t,(0,0),(.20,1),(.46,-.6),(.80,0),(2.4,0),(2.75,.5),(3.2,0)); c.root[:,1]-=.012*dip
    osc=np.where((t>.70)&(t<2.45),np.sin(2*np.pi*(t-.70)*1.95),0)*SM(.70,.95,t)*(1-SM(2.1,2.45,t)); amp=K(t,(0,1),(.9,1),(2.4,.62)); osc=follow(osc*amp,5,.8); wr=follow(osc,2.9,.42)
    mul(c,'hips',E(0,2.2*up,-.8*osc,n)); mul(c,'spine',E(0,1.5*up,1.6*up+.5*osc,n)); mul(c,'chest',E(-1.2*up,2.0*up,2.6*up+.8*osc,n)); mul(c,'upperChest',E(-1.0*up,1.5*up,1.6*up+.5*osc,n)); hd=follow(up,1.7,.75); mul(c,'neck',E(-1*hd,-3.5*hd,-3.2*hd,n)); mul(c,'head',E(-2.2*hd+1.0*dip,-3.5*hd,-5.6*hd-1.5*follow(osc,2.4,.6),n))
    c.plant('left',.088,-.018,13); c.plant('right',-.088,-.030,12,heel=K(t,(0,0),(.45,0),(.75,9),(2.6,9),(3.05,0))); hang(c,'left')
    # 右手（她的右手，画面左边）
    sd='right'; k=-1; c.fk(); sh=c.P[sd+'UpperArm']; sL=-15*up; mul(c,'rightShoulder',E(0,-4*up,-12*up,n)); c.fk(); sh=c.P[sd+'UpperArm']; L=OFF; hangp=sh+nrm(np.array([[k*.13,-1,.10]]))*.434*.965
    fa=np.radians(74+19*osc); ua_el=np.radians(-34+3.5*osc); lu,lf=.219,.215; el=sh+np.stack([k*np.cos(ua_el)*.80*lu,np.sin(ua_el)*lu,np.zeros(n)+.36*lu],1); wrist=el+np.stack([k*np.cos(fa)*lf,np.sin(fa)*lf*.985,np.zeros(n)+.16*lf],1)
    mid=sh+np.array([k*.235,-.165,.185]); u=np.clip(up,0,1.06)[:,None]; q=np.clip(u,0,1); path=(1-q)**2*hangp+2*q*(1-q)*mid+q*q*wrist+(u-q)*(wrist-mid); pole=(1-q)*np.array([k*.45,0,-1.])+q*np.array([k*.62,-1.0,-.10]); c.two(sd,'arm',path,pole)
    fore=nrm(path-c.P[sd+'LowerArm']); fd=nrm(fore+np.stack([-k*.0-.34*(wr-osc)*k*-1,np.zeros(n),np.zeros(n)],1)*q+np.array([k*.06,0,.0])*q+(1-q)*np.array([-k*.05,-.05,.10])); pd=nrm((1-q)*np.array([-k*1.,-.05,-.38])+q*np.stack([np.zeros(n)+k*.10,np.zeros(n)+.02,np.ones(n)],1)); mix=q; fl=follow(np.clip(up,0,1),2.4,.5); c.two(sd,'arm',path,pole,c.hand(sd,fd,pd))
    base=np.array([16,20,24,28.]); opn=np.array([3,2,4,8.]); c.fingers(sd,base*(1-fl[:,None])+(opn+5*np.maximum(0,-osc)[:,None]*np.array([.3,.6,.9,1.2]))*fl[:,None],thumb=14*(1-fl)-8*fl,spread=1.5+6.5*fl); c.fingers('left',np.array([18,22,26,30.]),thumb=16,spread=1)
    blinks(c,[.30,2.66]); j=SM(.35,.65,t)*(1-SM(2.6,3.1,t)); talk=np.maximum(0,np.sin(2*np.pi*(t-.75)*3.2))*((t>.75)&(t<1.55)); c.e('smile',.45*(1-j)+.35*j); c.e('joy',.55*j*(1-.4*talk)); c.e('A',.30*talk); c.e('browfun',.25+.3*j); c.e('browjoy',.35*j); c.e('eyefun',.1+.2*j); c.gaze[:,1]=0; return c
if __name__=='__main__':
    c=idle(); c.save('idle',loop=True); print('脚底滑动',c.slide()); c=wave(); c.save('wave'); print('脚底滑动',c.slide())
