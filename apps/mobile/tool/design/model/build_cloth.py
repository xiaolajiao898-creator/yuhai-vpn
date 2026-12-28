# ------------------------------------------------------------------ 领子（沿领口一圈，往外翻，尖角在前面）
E2=Counter(tuple(sorted((iv[a],iv[b]))) for t in Is for a,b in ((t[0],t[1]),(t[1],t[2]),(t[2],t[0]))); adj={}
for (a,b),c in E2.items():
    if c==1: adj.setdefault(a,[]).append(b); adj.setdefault(b,[]).append(a)
rep={}; [rep.setdefault(v,k) for k,v in enumerate(iv)]; neck=None; seen=set()
for s0 in adj:
    if s0 in seen: continue
    lp=[s0]; seen.add(s0); c=s0
    while True:
        nx=[z for z in adj[c] if z not in seen]
        if not nx: break
        c=nx[0]; seen.add(c); lp.append(c)
    q=Ps[[rep[z] for z in lp]]
    if q[:,1].min()>1.29 and abs(q[:,0]).max()<.1: neck=q
nz=(neck[:,2].max()+neck[:,2].min())/2; ang=np.arctan2(neck[:,0],neck[:,2]-nz); o=np.argsort(ang); an=np.r_[ang[o]-2*np.pi,ang[o],ang[o]+2*np.pi]; nk=np.vstack([neck[o]]*3)
ring=lambda a: np.array([np.interp(a,an,nk[:,k]) for k in range(3)])
A0=.13; cols=77; aa=np.linspace(A0,2*np.pi-A0,cols); rows=[]
for a in aa:
    f=min(a,2*np.pi-a); base=ring(a); out=norm(np.array([math.sin(a),0,math.cos(a)])); front=1-float(smooth(.25,1.25,f)); wd=.038+.020*front; hgt=lerp(.019,.004,front)
    top=base+np.array([0,hgt,0])-out*.004; r=[base-np.array([0,.006,0])+out*.0005, top-np.array([0,.004,0]), top+out*.0028+np.array([0,.0008,0])]
    p=base+out*.004; dirv=norm(out*(1-.55*front)+np.array([math.sin(a)*.65*front,-1.0*front-.15,.10*front])); n_steps=7; st=wd/n_steps
    for k in range(1,n_steps+1):
        qn,n,_,_=surfn(p); tdir=norm(dirv-(dirv@n)*n); p=qn+tdir*st; qn,n,_,_=surfn(p); lift=.0052+.0030*math.sin(math.pi*k/n_steps)*(1-.3*front); r.append(qn+n*lift)
    rows.append(r)
Pc=np.array(rows).transpose(1,0,2); r_,c_=Pc.shape[:2]; Ic=grid(Pc,True); pc=Pc.reshape(-1,3); vv=np.r_[0,.08,.14,np.linspace(.26,1,r_-3)]; UVc=np.stack([np.tile(np.linspace(0,1,c_),r_),np.repeat(vv,c_)],1)
tex=Image.new('RGB',(64,512),NAVY); dd=ImageDraw.Draw(tex); dd.rectangle((0,440,64,458),fill=(196,228,92)); collar=material('Collar_CLOTH',tex,(.52,.62,.74),.0009)
def collarw(p,row):
    w=[(n,x) for n,x in surfw(p,drop=('J_Sec',))]
    if row<=2: w=[(n,x*.5) for n,x in w]+[('J_Bip_C_Neck',.18),('J_Bip_C_UpperChest',.32)]
    return w
add(pc,normals(pc,Ic),UVc,[collarw(p,i//c_) for i,p in enumerate(pc)],Ic,collar,'Collar')
# ------------------------------------------------------------------ 挂绳
lan=material('Lanyard_CLOTH',Image.new('RGB',(16,16),(30,64,98)),(.6,.68,.78),0); CLIP=np.array([0,1.158,0.0]); CLIP[2]=ztop(0,CLIP[1])+.0075
for sd in (1,-1):
    a=np.array([sd*.052,1.306]); b=np.array([sd*.0035,CLIP[1]+.006]); n=30; c=[]
    for u in np.linspace(0,1,n): xy=a+(b-a)*u+np.array([sd*.004*math.sin(math.pi*u),0]); c.append([xy[0],xy[1],ztop(*xy)+.0042])
    c=np.array(c); c[1:-1]=(c[:-2]+c[1:-1]+c[2:])/3; up=np.array([surfn(p)[1] for p in c]); tt,nn,bb=frames(c,up); hw=.0052; P2=np.stack([c-bb*hw,c-bb*hw*.6+nn*.0007,c+bb*hw*.6+nn*.0007,c+bb*hw],1); I=grid(P2,sd<0); q=P2.reshape(-1,3); N=np.repeat(nn,4,0); add(q,N,np.tile([[.5,.5]],(len(q),1)),[surfw(p,drop=('J_Sec',)) for p in q],I,lan,'Lanyard')
# ------------------------------------------------------------------ 胸牌：独立骨头，会摆
R.bone('J_Sec_Badge1','J_Bip_C_UpperChest',CLIP); BW,BH=.060,.088; R.bone('J_Sec_Badge1_end','J_Sec_Badge1',CLIP+[0,-BH-.012,0])
def badge_tex():
    W,H=600,880; im=Image.new('RGB',(W,H),(248,248,243)); d=ImageDraw.Draw(im); face=Image.open('/mnt/user-data/uploads/8e585f5a-IMG_7940.png').convert('RGB'); s=face.width/900; pf=face.crop((int(170*s),int(20*s),int(730*s),int(700*s))).resize((300,364),Image.LANCZOS); m=Image.new('L',pf.size,0); ImageDraw.Draw(m).rounded_rectangle((0,0,299,363),30,fill=255)
    d.rounded_rectangle((235,36,365,62),13,fill=(205,210,205)); im.paste(pf,(52,120),m); d.rounded_rectangle((400,150,552,302),30,fill=(187,239,104))
    for q in (-1,0,1): pts=[(424+104*t,226+q*36-math.sin(t*2*math.pi)*13) for t in np.linspace(0,1,40)]; d.line(pts,fill=(18,38,34),width=17,joint='curve'); [d.ellipse((x-8,y-8,x+8,y+8),fill=(18,38,34)) for x,y in (pts[0],pts[-1])]
    d.rounded_rectangle((400,330,552,346),8,fill=(214,220,214)); d.rounded_rectangle((400,372,520,388),8,fill=(214,220,214))
    from PIL import ImageFont; f=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',118); t='Aveline'; w=d.textlength(t,font=f); d.text(((W-w)/2,560),t,font=f,fill=(16,30,40)); d.rounded_rectangle((110,740,490,762),11,fill=(187,239,104)); return im
card=material('Badge_CLOTH',badge_tex(),(.80,.84,.86),.0008); metal=material('Clip_CLOTH',Image.new('RGB',(16,16),(176,184,188)),(.6,.64,.7),.0006)
def box(cx,cy,cz,w,h,dp,rad,mat,uvfull,name,bone):
    n=6; pts=[]
    for (sx,sy,a0) in ((1,1,0),(-1,1,90),(-1,-1,180),(1,-1,270)):
        for k in range(n+1): a=math.radians(a0+90*k/n); pts.append((sx*(w/2-rad)+rad*math.cos(a),sy*(h/2-rad)+rad*math.sin(a)))
    pts=np.array(pts); K=len(pts); fr=np.c_[pts[:,0]+cx,pts[:,1]+cy,np.full(K,cz+dp/2)]; bk=fr-[0,0,dp]; uv=np.c_[.5+pts[:,0]/w,.5-pts[:,1]/h]
    P=np.vstack([fr,[[cx,cy,cz+dp/2]],bk,[[cx,cy,cz-dp/2]],fr,bk]); N=np.vstack([np.tile([0,0,1.],(K+1,1)),np.tile([0,0,-1.],(K+1,1)),np.c_[norm(pts),np.zeros(K)],np.c_[norm(pts),np.zeros(K)]]); U=np.vstack([uv,[[.5,.5]],uv*0+.02,[[.02,.02]],uv*0+.02,uv*0+.02]); I=[]
    for k in range(K): q=(k+1)%K; I+=[[K,k,q],[2*K+1,K+1+q,K+1+k],[2*K+2+k,3*K+2+k,2*K+2+q],[2*K+2+q,3*K+2+k,3*K+2+q]]
    add(P,N,U,[[(bone,1)]]*len(P),np.array(I),mat,name)
box(CLIP[0],CLIP[1]-.004,CLIP[2]+.001,.011,.018,.004,.002,metal,0,'Clip','J_Sec_Badge1'); box(CLIP[0],CLIP[1]-.012-BH/2,CLIP[2],BW,BH,.0028,.006,card,1,'Badge','J_Sec_Badge1')
# ------------------------------------------------------------------ 百褶裙：22 个刀褶，12 条骨链 × 3 节
YT,YB=.905,.592; NP=22; CH=20; hipz=.002; SR=[.892,.832,.772,.712,.652,.592]      # SR: 每一行布点的高度
def ell(y): t=(YT-y)/(YT-YB); return lerp(.146,.232,t**1.45),lerp(.102,.192,t**1.45)
def skp(a,y,off): rx,rz=ell(min(y,YT)); return np.array([math.sin(a)*(rx+off),y,hipz+math.cos(a)*(rz+off)])
hips='J_Bip_C_Hips'
for c_i in range(CH):
    for r_i,y in enumerate(SR): R.bone('J_Sec_Skirt%02d_%d'%(c_i,r_i),hips,skp(2*math.pi*c_i/CH,y,.004))
def skw(a,y):
    f=(a/(2*math.pi)*CH)%CH; c0=int(f)%CH; c1=(c0+1)%CH; fr=f-int(f)
    if y>=SR[0]: return [(hips,1)]
    r=min(int((SR[0]-y)/.06),4); s=min((SR[r]-y)/.06,1); rw={}
    def put(k,w): 
        k=min(k,4)
        if k<0: rw[-1]=rw.get(-1,0)+w
        else: rw[k]=rw.get(k,0)+w
    if s<.5: put(r,.5+s); put(r-1,.5-s)
    else: put(r,1.5-s); put(r+1,s-.5)
    o={}
    for k,w in rw.items():
        for cc,q in ((c0,1-fr),(c1,fr)): n=hips if k<0 else 'J_Sec_Skirt%02d_%d'%(cc,k); o[n]=o.get(n,0)+w*q
    return list(o.items())
nr=17; ys=np.linspace(YT,YB,nr); prof=[(0,0.0),(.30,.40),(.62,.78),(.90,1.0),(1.00,1.04)]; D=2*math.pi/NP; outP=[];outN=[];outU=[];outW=[];outI=[]; base=0
for k in range(NP):
    th0=k*D-.5*D
    for kind in (0,1):
        pr=prof if kind==0 else [(1.00,1.04),(.90,.35),(.84,.02),(1.0,0.0)]
        P3=[];U=[];W3=[]
        for i,y in enumerate(ys):
            t=(YT-y)/(YT-YB); amp=.0012+.0140*t**1.5
            for (q,o_) in pr: a=th0+q*D; P3.append(skp(a,y,amp*o_)); U.append(((q if kind==0 else .97),t)); W3.append(skw(a%(2*math.pi),y))
        P3=np.array(P3); G3=P3.reshape(nr,len(pr),3); I=grid(G3,True); N=normals(P3,I,False); outP.append(P3); outN.append(N); outU+=U; outW+=W3; outI.append(I+base); base+=len(P3)
Pk=np.vstack(outP); Nk=np.vstack(outN); rad=norm(np.c_[Pk[:,0],0*Pk[:,0],Pk[:,2]-hipz]); 
tx=np.zeros((512,256,3)); uu=np.linspace(0,1,256)[None,:,None]; vv2=np.linspace(0,1,512)[:,None,None]; c0=np.array([33,50,74.]); c1=np.array([26,40,61.]); tx=c0*(1-vv2)+c1*vv2; tx=np.broadcast_to(tx,(512,256,3)).copy(); tx*= (1-.42*np.exp(-uu/.05))*(1+.16*np.exp(-((uu-.80)/.10)**2)); tx[:, int(.93*256):]*=.52
skm=material('Skirt_CLOTH',Image.fromarray(tx.clip(0,255).astype(np.uint8)),(.56,.62,.74),.0008); add(Pk,Nk,outU,outW,np.vstack(outI),skm,'Skirt')
# ------------------------------------------------------------------ 白袜：把小腿皮肤往外推一层；乐福鞋：来自 CC0 模型
bp=prims['Body_00_SKIN']; Pb=get(bp,'POSITION').astype(float); Ib=idx(bp); Nb=get(bp,'NORMAL').astype(float); Jb=get(bp,'JOINTS_0').astype(int); Wb=get(bp,'WEIGHTS_0').astype(float)
SY=.205; tri=Ib[(Pb[Ib][:,:,1].max(1)<SY+.03)&(np.abs(Pb[Ib][:,:,0]).max(1)<.2)]; use=np.unique(tri); mp={v:i for i,v in enumerate(use)}; q=Pb[use]; nq=norm(Nb[use]); yk=np.minimum(q[:,1],SY); infl=np.where(q[:,1]<.092,lerp(-.0075,.0030,smooth(.060,.092,q[:,1])),.0032)+.0016*np.clip((q[:,1]-(SY-.03))/.03,0,1); q=np.c_[q[:,0],yk,q[:,2]]+nq*infl[:,None]*[1,.2,1]
rib=np.full((256,256,3),250.); rib*= (1-.05*(np.sin(np.linspace(0,2*np.pi*44,256))>.2))[None,:,None]; sock=material('Sock_CLOTH',Image.fromarray(rib.clip(0,255).astype(np.uint8)),(.80,.84,.92),.0008)
az=np.arctan2(q[:,0]-np.sign(q[:,0])*.078,q[:,2]); add(q,nq,np.stack([az/(2*np.pi)+.5,1-q[:,1]/SY],1),[[(bn[a],w) for a,w in zip(Jb[v],Wb[v]) if w>0] for v in use],np.vectorize(mp.get)(tri),sock,'Sock')
h=GLB('shino.glb'); hr=Rig(h); hp2=[p for m in h.j['meshes'] for p in m['primitives'] if 'Shoes' in h.j['materials'][p['material']]['name']][0]; Pz=h.acc(hp2['attributes']['POSITION']).astype(float)*[-1,1,-1]; Iz=h.acc(hp2['indices']).reshape(-1,3).astype(int); us=np.unique(Iz); mz={v:i for i,v in enumerate(us)}; Uz=h.acc(hp2['attributes']['TEXCOORD_0']).astype(float)[us]; Pz=Pz[us]; Iz=np.vectorize(mz.get)(Iz)
old=get(prims['Shoes_01_CLOTH'],'POSITION').astype(float); shoes=[]
hf={s:hr.pos('J_Bip_%s_Foot'%s)*[-1,1,-1] for s in 'LR'}; ff={s:R.pos('J_Bip_%s_Foot'%s) for s in 'LR'}; print('foot base',ff['L'].round(3),'shino',hf['L'].round(3))
new=np.empty_like(Pz)
for s,sg in (('L',1),('R',-1)):
    m=(Pz[:,0]*np.sign(hf['L'][0])*sg)>0; o=old[old[:,0]*sg>0]; z=Pz[m]; k=(o[:,2].max()-o[:,2].min())/(z[:,2].max()-z[:,2].min())*.985; c=z-[(z[:,0].min()+z[:,0].max())/2,z[:,1].min(),(z[:,2].min()+z[:,2].max())/2]; new[m]=c*[k*1.02,k*1.05,k]+[(o[:,0].min()+o[:,0].max())/2,0,(o[:,2].min()+o[:,2].max())/2]
im=Image.open('shino_tex/F00_001_Shoes_01.png').convert('RGB'); im=mul(im,(1.55,1.12,1.0)); shm=material('Loafer_CLOTH',im,(.62,.55,.60),.0009); tb={s:R.pos('J_Bip_%s_ToeBase'%s) for s in 'LR'}
def shoew(p): s='L' if p[0]>0 else 'R'; w=float(smooth(tb[s][2]-.018,tb[s][2]+.018,p[2])); return [('J_Bip_%s_Foot'%s,1-w),('J_Bip_%s_ToeBase'%s,w)]
add(new,normals(new,Iz),Uz,[shoew(p) for p in new],Iz,shm,'Loafer')
# 脚被鞋盖住的皮肤、原来的运动鞋都去掉
Ib2=Ib[~((Pb[Ib][:,:,1].max(1)<SY-.02)&(np.abs(Pb[Ib][:,:,0]).max(1)<.2))]; k=g.add(Ib2.astype(np.uint32).reshape(-1,1),'SCALAR',34963); bp['indices']=k; bm=[m for m in j['meshes'] if m['name']=='Body'][0]; bm['primitives']=[p for p in bm['primitives'] if j['materials'][p['material']]['name']!='Shoes_01_CLOTH']
