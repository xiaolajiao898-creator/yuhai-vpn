from clips2 import *
def behind(c,sway,q=None):
    """双手背在身后：右手握左手腕，肘往外"""
    n=c.n; c.fk(); C=c.W['spine']; ps=c.P['spine']; q=np.ones((n,1)) if q is None else q
    for s,k,o in (('left',1,(.012,-.012,-.150)),('right',-1,(-.022,.020,-.168))):
        mul(c,s+'Shoulder',E(0,k*-6,k*-1,n)); c.fk(); tgt=ps+(C@np.array(o)); pole=nrm(np.array([k*1.,-.10,-.38])); h=HL(k); sh=c.P[s+'UpperArm']; hg=sh+np.array(h[0])*.434; md=sh+np.array([k*.46,-.80,-.30])*.434; t2=(1-q)**2*hg+2*q*(1-q)*md+q*q*tgt; pl=(1-q)*np.array(h[1])+q*pole; c.two(s,'arm',t2,pl); fd=nrm((1-q)*np.array(h[2])+q*(C@np.array([-k*.86,-.42,.05]))); pd=nrm((1-q)*np.array(h[3])+q*(C@np.array([0.05*k,.12,-1.]))); c.two(s,'arm',t2,pl,c.hand(s,fd,pd)); c.fingers(s,np.array([30,36,40,42.]) if k<0 else np.array([18,22,26,30.]),thumb=20,spread=0)
def idle(dur=9.0):
    c=Clip(dur); t=c.t; n=c.n; per=dur; lp=lambda x,f,z: follow(np.r_[x,x,x],f,z)[n:2*n]
    w=lp(K(t,(0,-1.0),(3.6,-.96),(4.9,.95),(8.0,.92),(8.98,-1.0)),1.5,.78); stance(c,w); c.root[:,0]=w*.040; mul(c,'hips',E(0,-2.5*w,2.2*w,n)); mul(c,'spine',E(0,1.5*w,-1.6*w,n)); mul(c,'chest',E(-1.5,1.6*w,-1.3*w,n)); sw=lp(np.sin(2*np.pi*t/per*4),1.6,.8); mul(c,'chest',E(0,2.2*sw,.5*sw,n)); breathe(c,dur/3,1.1)
    yw=K(t,(0,-4),(1.5,-5),(1.85,-17),(3.3,-18),(3.75,3),(5.6,5),(5.95,17),(7.2,18),(7.6,-2),(9,-4)); pt=K(t,(0,1),(1.5,1),(1.85,-2),(3.3,-2.5),(3.75,2),(5.6,1),(5.95,-3),(7.2,-3),(7.6,2),(9,1)); hy=lp(yw,2.0,.88); hp=lp(pt,2.0,.88); hw=lp(w,1.2,.7)
    mul(c,'neck',E(hp*.35,hy*.35,-1.4*hw,n)); mul(c,'head',E(hp*.65+noise(t,3,.3,per)*.5,hy*.65+noise(t,4,.25,per)*.7,-4.6*hw+noise(t,5,.2,per)*.7,n)); c.gaze[:,0]=np.clip((yw-hy)*1.5,-17,17); c.gaze[:,1]=pt-hp
    free=np.clip(-w,0,1); free2=np.clip(w,0,1); tapL=lp(K(t,(0,0),(2.35,0),(2.5,1),(2.65,0),(2.8,1),(2.95,0),(9,0)),6,.9)
    c.plant('left',.100+.006*free,-.010+.030*free,10+7*free,heel=0,lift=0); c.L['leftFoot']=c.L['leftFoot']; c.plant('right',-.100-.006*free2,-.018+.028*free2,10+7*free2,heel=9*np.clip(free2*1.0-.2,0,1)); behind(c,w)
    blinks(c,[1.68,3.62,5.75,5.98,7.45]); c.e('smile',.50+.08*np.sin(2*np.pi*t/dur)); c.e('browfun',.12); c.e('eyefun',.08); return c
def think2(dur=5.0):
    c=think(dur); return c
if __name__=='__main__':
    c=idle(); c.save('idle',loop=True); print('脚底滑动',c.slide())
    # 所有一次性动作都从新的站姿出发、回到新的站姿
