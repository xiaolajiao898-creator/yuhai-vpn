"""第十轮动作：站着的时候更有生气（踮脚、看远处、对你笑），加一段「手搭凉棚往远处看」；
垂着的手离裙子远一点，不会插进衣服。"""
import clips1,clips2,clips3,clips4
from clips4 import *
_hang=clips1.hang
def hang(c,side,out=.205,**k): return _hang(c,side,out=np.maximum(np.asarray(out,float),.13)+(0 if np.ndim(out) or out!=.205 else 0),**k)
HL=lambda k:([k*.225,-.930,.12],[k*.45,0,-1.],[-k*.02,-1,.12],[-k*1.,-.05,-.38])
for m in (clips1,clips2,clips3,clips4): m.hang=hang; m.HL=HL
def behind1(c,s,q):
    """一只手背到身后；q: 0 垂在身侧，1 背在身后"""
    n=c.n; k=1 if s=='left' else -1; o=(.012,-.012,-.150) if k>0 else (-.022,.020,-.168); q=np.asarray(q,float).reshape(-1,1)*np.ones((n,1)); c.fk(); C=c.W['spine']; ps=c.P['spine']; mul(c,s+'Shoulder',Ro.from_euler('YXZ',np.c_[k*-6*q[:,0],0*q[:,0],k*-1*q[:,0]],degrees=True).as_matrix()); c.fk(); tgt=ps+(C@np.array(o)); pole=nrm(np.array([k*1.,-.10,-.38])); h=HL(k); sh=c.P[s+'UpperArm']; hg=sh+np.array(h[0])*.434; md=sh+np.array([k*.50,-.80,-.30])*.434; t2=(1-q)**2*hg+2*q*(1-q)*md+q*q*tgt; pl=(1-q)*np.array(h[1])+q*pole; c.two(s,'arm',t2,pl); fd=nrm((1-q)*np.array(h[2])+q*(C@np.array([-k*.86,-.42,.05]))); pd=nrm((1-q)*np.array(h[3])+q*(C@np.array([.05*k,.12,-1.]))); c.two(s,'arm',t2,pl,c.hand(s,fd,pd)); a=np.array([30,36,40,42.]) if k<0 else np.array([18,22,26,30.]); b=np.array([16,20,24,28.]); c.fingers(s,b*(1-q)+a*q,thumb=14+6*q[:,0],spread=1.5*(1-q[:,0])); return t2,pl,fd,pd
def rise_(t,a,b,e,f):
    """踮脚：先微微一沉，脚跟抬起来停一下，再落回去、膝盖缓一下"""
    return K(t,(0,0),(a,0),(a+.17,-.28),(b,1),(e,.94),(f,0),(f+.13,-.34),(f+.40,0),(t[-1]+.1,0))
def base(c,w,rs,per):
    n=c.n; t=c.t; stance(c,w); up=np.maximum(rs,0); dn=np.maximum(-rs,0); c.root[:,0]=w*.040; c.root[:,1]+=.043*up-.020*dn; c.root[:,2]+=.012*up
    mul(c,'hips',E(0,-2.5*w,2.2*w,n)); mul(c,'spine',E(-1.5*up+2.*dn,1.5*w,-1.6*w,n)); mul(c,'chest',E(-1.5-2.2*up+1.5*dn,1.6*w,-1.3*w,n)); return up,dn
def feet(c,w,up,le=0,re=0):
    f1=np.clip(-w,0,1); f2=np.clip(w,0,1); c.plant('left',.100+.006*f1,-.010+.030*f1,10+7*f1,heel=25*up+le); c.plant('right',-.100-.006*f2,-.018+.028*f2,10+7*f2,heel=np.maximum(25*up,9*np.clip(f2-.2,0,1))+re)
def idle(dur=9.0):
    """待机：重心慢慢换、踮一下脚、看看旁边、抬头看天，中间对着你笑一下"""
    c=Clip(dur); t=c.t; n=c.n; per=dur; lp=lambda x,f,z: follow(np.r_[x,x,x],f,z)[n:2*n]; pu=lambda a,b,r=.16: SM(a,a+r,t)*(1-SM(b-r,b,t))
    w=lp(K(t,(0,-1.0),(4.35,-.96),(5.30,.95),(8.05,.92),(8.98,-1.0)),1.5,.78); rs=lp(rise_(t,3.30,3.78,4.02,4.24),5.5,.75); up,dn=base(c,w,rs,per)
    sw=lp(np.sin(2*np.pi*t/per*4),1.6,.8); mul(c,'chest',E(.35*noise(t,11,.22,per),2.0*sw,.6*sw,n)); mul(c,'spine',E(0,.5*noise(t,12,.22,per),.5*noise(t,13,.2,per),n)); b=breathe(c,dur/3,1.15)
    for s,k in (('left',1),('right',-1)): mul(c,s+'Shoulder',E(0,0,k*(.9*b+5.0*up-2*dn),n))
    yw=K(t,(0,-3),(1.25,-4),(1.62,-19),(2.75,-20),(3.15,2),(5.45,4),(6.75,3),(7.12,17),(8.15,18),(8.5,-1),(9,-3)); pt=K(t,(0,1),(1.25,1),(1.62,-2),(2.75,-2.5),(3.15,1),(3.8,-3),(4.3,3),(4.8,1),(6.75,1),(7.12,-9),(8.15,-10),(8.5,1),(9,1)); rl=K(t,(0,0),(5.3,0),(5.75,7),(6.6,7.5),(7.1,-1),(8.1,-2),(8.6,0),(9,0)); hy=lp(yw,2.0,.86); hp=lp(pt,2.2,.8); hr=lp(rl,1.9,.8); hw=lp(w,1.2,.7)
    mul(c,'upperChest',E(0,hy*.12,0,n)); mul(c,'neck',E(hp*.35,hy*.33,-1.4*hw+.3*hr,n)); mul(c,'head',E(hp*.65+noise(t,3,.3,per)*.6,hy*.62+noise(t,4,.25,per)*.8,-4.4*hw+.7*hr+noise(t,5,.2,per)*.8,n)); c.gaze[:,0]=np.clip((yw-hy)*1.5+1.0*noise(t,21,.5,per),-17,17); c.gaze[:,1]=np.clip((pt-hp)*1.1+.6*noise(t,22,.5,per),-10,10)
    feet(c,w,up); c.fk(); behind1(c,'left',np.ones(n)); behind1(c,'right',np.ones(n))
    j=pu(5.72,6.78,.17); blinks(c,[1.42,3.02,4.30,7.0,7.24,8.42]); c.exp['blink']=c.exp['blink']*(1-j); c.e('eyejoy',.92*j); c.e('smile',.50+.06*np.sin(2*np.pi*t/dur)+.10*j); c.e('joy',.34*pu(5.66,6.9,.25)); c.e('browjoy',.35*j); c.e('browfun',.14); c.e('browup',.22*pu(3.55,4.3,.2)+.2*pu(7.1,8.3,.2)); c.e('eyefun',.08); return c
def look(dur=5.2):
    """往远处看：右手搭在额前，身子前倾踮起脚，从一边看到另一边，看到了，笑着放下手"""
    c=Clip(dur); t=c.t; n=c.n; W0=-1.0; w=follow(K(t,(0,W0),(.35,W0),(1.0,.55),(1.9,.50),(2.6,-.45),(3.4,-.5),(4.2,W0),(dur,W0)),1.6,.82); w[0]=W0; rs=follow(rise_(t,.75,1.25,2.95,3.22),4.2,.8); up,dn=base(c,w,rs*.62,dur); b=breathe(c,dur/2,.9)
    v=follow(SM(.30,1.0,t)*(1-SM(3.25,3.95,t)),2.6,.80); hold=SM(.8,1.2,t)*(1-SM(3.1,3.5,t)); lean=follow(SM(.7,1.3,t)*(1-SM(3.0,3.5,t)),2.,.85)
    mul(c,'spine',E(3.5*lean,0,0,n)); mul(c,'chest',E(3.0*lean,0,1.5*v,n)); yw=K(t,(0,-3),(.45,-3),(1.0,-17),(1.75,-19),(2.55,17),(3.05,19),(3.45,2),(dur,-3)); hy=follow(yw,2.0,.88); mul(c,'spine',E(0,.22*hy,0,n)); mul(c,'chest',E(0,.24*hy,0,n)); mul(c,'upperChest',E(0,.12*hy,0,n)); hw=follow(w,1.3,.75); pt=K(t,(0,1),(.7,1),(1.1,-3),(3.0,-3),(3.45,2),(dur,1)); hp=follow(pt,2.2,.8)
    mul(c,'neck',E(-3.0*lean+hp*.35,.24*hy,-1.4*hw,n)); mul(c,'head',E(-3.5*lean+hp*.65,.36*hy,-4.4*hw+2.5*v,n)); c.gaze[:,0]=np.clip((yw-hy)*1.3,-16,16); feet(c,w,up,re=0)
    behind1(c,'left',np.ones(n)); q0=1-SM(.02,.42,t)*(1-SM(4.15,4.95,t)); hs,pl0,fd0,pd0=behind1(c,'right',q0); k=-1; mul(c,'rightShoulder',E(0,-5*v,-11*v,n)); c.fk(); H=c.P['head']; W=c.W['head']; sh=c.P['rightUpperArm']; q=np.clip(v,0,1.03)[:,None]; qq=np.clip(q,0,1)
    brow=H+(W@np.array([-.090,.121,.142])); mid=sh+np.array([k*.72,-.35,.55])*.434; tgt=(1-q)**2*hs+2*q*(1-q)*mid+q*q*brow; pol=nrm((1-qq)*pl0+qq*np.array([k*1.,-.35,.30])); c.two('right','arm',tgt,pol); fd=nrm((1-qq)*fd0+qq*(W@np.array([.93,.20,.30]))); pd=nrm((1-qq)*pd0+qq*(W@np.array([.10,-1.,.28]))); c.two('right','arm',tgt,pol,c.hand('right',fd,pd)); a=c.fing['R'][:,1:5].copy(); th=c.fing['R'][:,0].copy(); f=follow(qq[:,0],2.6,.7)[:,None]; c.fingers('right',a*(1-f)+np.array([5,5,7,10.])*f,thumb=th*(1-f[:,0])+16*f[:,0],spread=1.0*f[:,0])
    s=SM(3.05,3.35,t)*(1-SM(4.5,4.95,t)); blinks(c,[.55,2.12,3.08,4.35]); c.e('smile',.50*(1-hold)+.28*hold+.12*s); c.e('small',.18*hold); c.e('browup',.45*hold); c.e('joy',.42*s); c.e('browjoy',.35*s); c.e('browfun',.14); c.e('eyefun',.08+.25*s); c.e('O',.16*np.exp(-((t-2.75)/.22)**2)); return c
def think(dur=5.0):
    """检测中（循环）：一手托下巴、一手托肘，眼睛看来看去，食指轻点。小臂比第八轮往前让开，不会陷进衣服"""
    c=Clip(dur); t=c.t; n=c.n; per=dur; w=.62+.06*noise(t,2,.3,per); stance(c,w); breathe(c,dur/2,.9); wv=np.sin(2*np.pi*t/per); yy=follow(np.tile(K(t,(0,8),(1.3,8),(1.7,-7),(3.2,-7),(3.6,8),(5,8)),3),1.9,.9)[n:2*n]; mul(c,'chest',E(2,-3,1,n)); mul(c,'neck',E(3,-2+.3*yy,-2,n)); mul(c,'head',E(4+noise(t,8,.4,per)*.6,.6*yy,-5+.8*wv,n)); c.plant('left',.088,-.018,13); c.plant('right',-.092,.012,20,heel=0)
    c.fk(); H=c.P['head']; W=c.W['head']; C=c.W['upperChest']; ps=c.P['upperChest']; tap=np.maximum(0,np.sin(2*np.pi*t*8/per))**3
    lt=ps+(C@np.array([-.070,-.120,.232])); c.two('left','arm',lt,np.tile([.65,-.75,.1],(n,1))); c.two('left','arm',lt,np.tile([.65,-.75,.1],(n,1)),c.hand('left',C@np.array([-1.,.12,.18]),C@np.array([.05,1.,-.25]))); c.fingers('left',np.array([26,30,34,38.]),thumb=12,spread=1)
    rt=H+(W@np.array([-.052,-.128,.124])); mul(c,'rightShoulder',E(0,-4,-4,n)); c.two('right','arm',rt,np.tile([-.42,-1.,.86],(n,1))); c.two('right','arm',rt,np.tile([-.42,-1.,.86],(n,1)),c.hand('right',W@np.array([.42,.88,-.04]),W@np.array([.30,.05,-.95]))); c.fingers('right',np.stack([30-14*tap,66+0*t,72+0*t,74+0*t],1),thumb=6,spread=1)
    c.e('smile',.22); c.e('small',.25); c.e('browup',.18+.12*wv); blinks(c,[.9,2.45,4.3]); c.gaze[:,0]=np.clip(yy*1.5,-13,13)*1.0; c.gaze[:,1]=-3; return c
from scipy.ndimage import maximum_filter1d
def calm(c,top=620,sig=5.0,loop=False,log=None):
    """手腕、前臂翻得太快（一两帧里翻过去）的地方，摊开到大约四分之一秒"""
    md='wrap' if loop else 'nearest'
    for s in ('left','right'):
        for b in ('Hand','LowerArm','UpperArm'):
            for _ in range(4):
                q=Ro.from_matrix(c.L[s+b]).as_quat()
                for i in range(1,len(q)):
                    if (q[i]*q[i-1]).sum()<0: q[i]=-q[i]
                v=np.r_[0,2*np.degrees(np.arccos(np.clip(np.abs((q[1:]*q[:-1]).sum(-1)),0,1)))*60]; lim=top*(1.0 if b=='Hand' else 1.3)
                if v.max()<=lim: break
                w=np.clip(gaussian_filter1d(maximum_filter1d((v>lim*.8).astype(float),int(sig*4)|1,mode=md),sig*.8,mode=md)*1.15,0,1)[:,None]; g=gaussian_filter1d(q,sig,axis=0,mode=md); g/=np.linalg.norm(g,axis=1,keepdims=True); o=q*(1-w)+g*w; c.L[s+b]=Ro.from_quat(o/np.linalg.norm(o,axis=1,keepdims=True)).as_matrix()
                if log is not None: log.append('%s%s %.0f'%(s,b,v.max()))
    c.fk()
def check(c,nm):
    print(nm,'脚底滑动',c.slide()); report(c,nm)
if __name__=='__main__':
    import sys
    for f in (idle,look,clips1.wave,clips2.cheer,clips2.bye,clips2.oops,clips2.run,think,clips2.point,clips4.go,clips4.halt,clips4.via):
        nm=f.__name__
        if len(sys.argv)>1 and nm not in sys.argv[1:]: continue
        c=f(); lp=nm in ('idle','run','think'); L=[]
        if nm not in ('run','go','halt','via'): calm(c,loop=lp,log=L)
        check(c,nm); print('   放慢',L); c.save(nm,step=1,loop=lp)
