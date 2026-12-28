"""把底模改造成艾丽。底模：pixiv VRM1_Constraint_Twist_Sample（可商用/可改/免署名）；乐福鞋：Sendagaya Shino（CC0）。"""
from rigkit import *; from PIL import Image, ImageDraw, ImageFilter, ImageChops; import io, copy, sys
HEAD=1.16                                   # 头放大一点，更接近原图比例
LIME=(178,216,58); NAVY=(21,46,68); SKINMUL=(1.0,.925,.845); WHITE=(250,250,246)
g=GLB('base.glb'); R=Rig(g); j=g.j
def png(im): b=io.BytesIO(); im.save(b,'PNG'); return b.getvalue()
def T(n): return Image.open('tex/%s.png'%n).convert('RGB')
def mul(im,c): a=np.asarray(im).astype(float)*np.array(c); return Image.fromarray(a.clip(0,255).astype(np.uint8))
prims={j['materials'][p['material']]['name']:p for m in j['meshes'] for p in m['primitives']}
get=lambda p,k: g.acc(p['attributes'][k]); idx=lambda p: g.acc(p['indices']).reshape(-1,3).astype(np.int64)
# ------------------------------------------------------------------ 贴图
for n in ('Body_00','Face_00'): g.replace_image(n,png(mul(T(n),SKINMUL)))
f=mul(T('Face_00'),SKINMUL); bl=Image.new('L',f.size,0); d=ImageDraw.Draw(bl)
for x in (355,669): d.ellipse((x-62,585,x+62,672),fill=120)
bl=bl.filter(ImageFilter.GaussianBlur(26)); f.paste(Image.new('RGB',f.size,(246,140,118)),(0,0),bl); g.replace_image('Face_00',png(f))
hair=np.asarray(T('Hair_00')).astype(float); g.replace_image('Hair_00',png(Image.fromarray((hair*[.60,.60,.64]).clip(0,255).astype(np.uint8))))
g.replace_image('HairBack_00',png(Image.new('RGB',(64,64),(58,39,33)))); g.replace_image('FaceBrow_00',png(Image.new('RGB',(64,16),(52,34,27))))
# 眼睛：深棕虹膜 + 底部暖光 + 左上大高光（照原画）
def iris():
    S=2; W,H=1024*S,512*S; base=T('EyeIris_00').resize((W,H),Image.LANCZOS); out=Image.new('RGB',(W,H),(20,10,6)); a=np.asarray(base.convert('L')).astype(float)
    for half in (0,1):
        x0=half*W//2; sub=a[:,x0:x0+W//2]>16; ys,xs=np.where(sub); cx,cy=(xs.min()+xs.max())/2+x0,(ys.min()+ys.max())/2; rx,ry=(xs.max()-xs.min())/2,(ys.max()-ys.min())/2
        yy,xx=np.mgrid[0:H,0:W//2]; X=(xx+x0-cx)/rx; Y=(yy-cy)/ry; r=np.hypot(X,Y); c=np.zeros((H,W//2,3)); top=np.array([46,24,15.]); bot=np.array([150,84,42.]); k=np.clip((Y+.35)/1.25,0,1)[...,None]
        c=top*(1-k)+bot*k; ring=np.clip((r-.80)/.2,0,1)[...,None]; c=c*(1-ring*.78); pup=np.clip((.47-r)/.05,0,1)[...,None]; c=c*(1-pup)+np.array([22,11,8.])*pup
        glow=np.exp(-((X/.52)**2+((Y-.66)/.24)**2))[...,None]; c=c+glow*np.array([92,58,28.])
        im=Image.fromarray(c.clip(0,255).astype(np.uint8)); dd=ImageDraw.Draw(im)
        def ell(ex,ey,w,h,col): dd.ellipse((cx-x0+(ex-w)*rx,cy+(ey-h)*ry,cx-x0+(ex+w)*rx,cy+(ey+h)*ry),fill=col)
        ell(-.30,-.40,.27,.24,(255,255,255)); ell(.36,.36,.12,.11,(255,244,230)); ell(-.02,-.62,.09,.07,(255,250,244)); out.paste(im,(x0,0))
    return out.filter(ImageFilter.GaussianBlur(1.2)).resize((1024,512),Image.LANCZOS)
g.replace_image('EyeIris_00',png(iris()))
# 上衣：青柠 Polo
def shirt():
    src=np.asarray(T('Tops_01').convert('L')).astype(float)/250; W,H=1024,2048; S=2; im=Image.new('RGB',(W*S,H*S),LIME); d=ImageDraw.Draw(im); k=1024/700*S; p=lambda x,y:(x*k,y*k)
    for oy in (0,700):
        # 袖口藏青滚边 + 一道细亮线
        for sx in (1,-1):
            X=lambda x: x if sx>0 else 700-x
            d.polygon([p(X(20),oy+176),p(X(47),oy+182),p(X(94),oy+312),p(X(60),oy+330)],fill=NAVY); d.line([p(X(50.5),oy+180),p(X(97.5),oy+312)],fill=(214,240,120),width=int(1.6*k))
        d.line([p(166,oy+566),p(534,oy+566)],fill=(150,186,44),width=int(1.1*k))     # 下摆车线
    # 门襟 + 两颗扣
    d.polygon([p(336.5,160),p(363.5,160),p(363.5,262),p(336.5,262)],fill=NAVY); d.line([p(336.5,262),p(363.5,262)],fill=(12,30,46),width=int(1.2*k))
    d.polygon([p(322,146),p(378,146),p(352,205),p(348,205)],fill=tuple(int(v*m) for v,m in zip((249,231,218),SKINMUL)))
    for y in (222,246): d.ellipse((*p(350-4,y-4),*p(350+4,y+4)),fill=(46,78,102),outline=(10,26,40),width=2)
    # 左胸三道波浪
    cx,cy,s=432,246,17; d.rounded_rectangle((*p(cx-s,cy-s),*p(cx+s,cy+s)),radius=int(7*k),outline=(150,190,46),width=int(1.1*k))
    for q in (-1,0,1):
        pts=[p(cx-s*.62+s*1.24*t,cy+q*s*.40-math.sin(t*2*math.pi)*s*.15) for t in np.linspace(0,1,40)]; d.line(pts,fill=(24,44,38),width=int(3.0*k),joint='curve'); [d.ellipse((x-1.5*k,y-1.5*k,x+1.5*k,y+1.5*k),fill=(24,44,38)) for x,y in (pts[0],pts[-1])]
    im=im.resize((W,H),Image.LANCZOS); sh=np.clip(src,.0,1.)[...,None]; sh=1-(1-sh)*1.7; return Image.fromarray((np.asarray(im)*sh.clip(.55,1)).astype(np.uint8))
g.replace_image('Tops_01',png(shirt())); g.replace_image('Bottoms_01',png(Image.new('RGB',(64,64),(20,34,52))))
# ------------------------------------------------------------------ 材质
def mtoon(m): return m['extensions']['VRMC_materials_mtoon']
for m in j['materials']:
    x=mtoon(m); n=m['name']; x['shadingToonyFactor']=.86; x['shadingShiftFactor']=-.02
    if 'SKIN' in n or n=='FaceMouth_00_FACE': x['shadeColorFactor']=[.93,.60,.50]
    if 'CLOTH' in n: x['shadeColorFactor']=[.62,.72,.70]
    if 'HAIR' in n: x['shadeColorFactor']=[.62,.52,.58]; m['emissiveFactor']=[.24,.13,.07] if n=='Hair_00_HAIR' else [0,0,0]
    if 'outlineColorFactor' in x: x['outlineColorFactor']=[.075,.032,.028]; x['outlineWidthFactor']=.0009
def material(name,tex,shade=(.62,.70,.74),outline=.0009,like='Tops_01_CLOTH'):
    m=copy.deepcopy([m for m in j['materials'] if m['name']==like][0]); m['name']=name; t=g.image(name,png(tex)); m['pbrMetallicRoughness']['baseColorTexture']={'index':t,'texCoord':0}; x=mtoon(m); x['shadeMultiplyTexture']={'index':t}; x['shadeColorFactor']=list(shade); x['outlineWidthFactor']=outline
    if outline==0: x['outlineWidthMode']='none'
    m.pop('normalTexture',None); m.pop('emissiveTexture',None); m['emissiveFactor']=[0,0,0]; j['materials'].append(m); return len(j['materials'])-1
# ------------------------------------------------------------------ 新皮肤（在头发那套 137 根骨头后面接新骨头）
hs=j['skins'][j['nodes'][2]['skin']]; JT=list(hs['joints']); jn=[j['nodes'][x]['name'] for x in JT]; EX=[]   # EX: 新网格
def J(name):
    if name not in jn: JT.append(R.name[name]); jn.append(name)
    return jn.index(name)
def add(P,N,UV,JW,I,mat,name):
    """JW: 每点 [(骨名,权重)...]"""
    Ja=np.zeros((len(P),4),np.uint16); Wa=np.zeros((len(P),4),np.float32)
    for q,lst in enumerate(JW):
        lst=sorted([x for x in lst if x[1]>1e-4],key=lambda x:-x[1])[:4]; s=sum(w for _,w in lst)
        for k,(n,w) in enumerate(lst): Ja[q,k]=J(n); Wa[q,k]=w/s
    EX.append(dict(name=name,mat=mat,P=np.asarray(P,np.float32),N=np.asarray(N,np.float32),UV=np.asarray(UV,np.float32),J=Ja,W=Wa,I=np.asarray(I)))
# ------------------------------------------------------------------ 头发改道
hb_=prims['HairBack_00_HAIR']; Pcap=get(hb_,'POSITION').astype(float); Ncap=norm(get(hb_,'NORMAL').astype(float)); g.set(hb_['attributes']['POSITION'],Pcap-Ncap*(.0055*smooth(1.40,1.47,Pcap[:,1]))[:,None])
hp=prims['Hair_00_HAIR']; P=get(hp,'POSITION').astype(float); UVh=get(hp,'TEXCOORD_0').astype(float); Ih=idx(hp); Jh=get(hp,'JOINTS_0').astype(int); Wh=get(hp,'WEIGHTS_0').astype(float)
from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
_,inv=np.unique(P.round(5),axis=0,return_inverse=True); inv=inv.ravel(); E=np.concatenate([Ih[:,[0,1]],Ih[:,[1,2]]]); _,l=connected_components(coo_matrix((np.ones(len(E)),(inv[E[:,0]],inv[E[:,1]])),shape=(inv.max()+1,)*2),directed=False); lab=l[inv]
ZC=-.015; PIV=R.M[R.name['J_Bip_C_Head']][:3,3].copy(); pre=lambda q: PIV+(np.asarray(q,float)-PIV)/HEAD   # 成品坐标 → 头放大之前的坐标
G0=(.096,1.394,-.020); G={sd:pre((sd*G0[0],G0[1],G0[2])) for sd in (1,-1)};   # 辫子从耳垂正下方出来（成品坐标）
keep=np.ones(len(P),bool); headJ=jn.index('J_Bip_C_Head'); rng=np.random.default_rng(7)
def rings(m):
    t=UVh[m,1]; o=np.argsort(t); tt=t[o]; cut=np.r_[True,np.diff(tt)>8e-4]; rid=np.empty(len(t),int); rid[o]=np.cumsum(cut)-1; return rid
def outward(c): o=c-np.array([0,c[1],ZC]) if c.ndim==1 else c-np.stack([0*c[:,1],c[:,1],0*c[:,1]+ZC],1); return norm(o)
drop=np.zeros(len(P),bool)
for q in range(lab.max()+1):
    m=np.where(lab==q)[0]
    if q in (12,10,16): continue                                   # 刘海、额角：保留
    if q not in (7,23,5,25,3,27): drop[m]=True; continue                     # 后脑和两侧：下面重新梳
    rid=rings(m); K=rid.max()+1; C=np.stack([np.bincount(rid,P[m][:,a],K)/np.bincount(rid,minlength=K) for a in range(3)],1); t=np.linspace(0,1,K); side=1 if C[:,0].mean()>0 else -1; O=P[m]-C[rid]; To,No,Bo=frames(C,outward(C)); comp=np.stack([(O*X[rid]).sum(1) for X in (To,No,Bo)],1)
    cut={7:1.368,23:1.368,5:1.398,25:1.398,3:1.418,27:1.418}[q]; t1=np.interp(cut,C[::-1,1],t[::-1]); Cn=np.stack([np.interp(t*t1,t,C[:,a]) for a in range(3)],1); Tn,Nn,Bn=frames(Cn,outward(Cn)); w=np.clip(1.0-.38*t,.3,1); cmp=comp*w[rid][:,None]; P[m]=Cn[rid]+cmp[:,:1]*Tn[rid]+cmp[:,1:2]*Nn[rid]+cmp[:,2:]*Bn[rid]
    for a in m: w1=float(smooth(1.47,1.40,P[a,1]))*.8; Jh[a]=[headJ,jn.index('J_Sec_Hair1_11' if side<0 else 'J_Sec_Hair1_12'),0,0]; Wh[a]=[1-w1,w1,0,0]
Ih=Ih[~drop[Ih[:,0]]]; hp['indices']=g.add(Ih.astype(np.uint32).reshape(-1,1),'SCALAR',34963); P[drop]=[0,1.5,0]
g.set(hp['attributes']['POSITION'],P); g.set(hp['attributes']['NORMAL'],normals(P,Ih)); g.set(hp['attributes']['JOINTS_0'],Jh); g.set(hp['attributes']['WEIGHTS_0'],Wh)
# HEMFLARE 下摆放宽一点，盖住裙腰
_ps=get(prims['Tops_01_CLOTH'],'POSITION').astype(float); _w=smooth(.96,.83,_ps[:,1])*(np.abs(_ps[:,0])<.25); _d=norm(np.c_[_ps[:,0],0*_ps[:,0],_ps[:,2]]); g.set(prims['Tops_01_CLOTH']['attributes']['POSITION'],_ps+_d*(_w*.011)[:,None])
# ------------------------------------------------------------------ 上衣曲面（给辫子、领子、挂绳贴着走）
sp=prims['Tops_01_CLOTH']; Ps=get(sp,'POSITION').astype(float); Is=idx(sp); Js=get(sp,'JOINTS_0').astype(int); Ws=get(sp,'WEIGHTS_0').astype(float); S=Surf(Ps,Is); bodyskin=j['skins'][j['nodes'][0]['skin']]['joints']; bn=[j['nodes'][x]['name'] for x in bodyskin]
_,iv=np.unique(Ps.round(5),axis=0,return_inverse=True); iv=iv.ravel(); from collections import Counter
sn=normals(Ps,Is); S.vn=sn
def surfn(p):
    q,k,dist=S.nearest(p); A=Ps[Is[k]]; b=np.linalg.lstsq(np.vstack([A.T,np.ones(3)]),np.r_[q,1],rcond=None)[0].clip(0,1); return q,norm((sn[Is[k]]*b[:,None]).sum(0)),k,b
def surfw(p,drop=()):
    q,n,k,b=surfn(p); o={}
    for v,w in zip(Is[k],b):
        for a,x in zip(Js[v],Ws[v]):
            nm=bn[a]
            if x>0 and not any(z in nm for z in drop): o[nm]=o.get(nm,0)+w*x
    return list(o.items())
# ------------------------------------------------------------------ 麻花辫
def ztop(x,y):
    h=S.ray((x,y,1),(0,0,-1)); return h[0][2] if h else None
hairmat=[i for i,m in enumerate(j['materials']) if m['name']=='Hair_00_HAIR'][0]

HC=np.array([0,1.473,-.013]); HA=np.array([.1045,.1440,.1215])
def shell(u,off=0): u=norm(u); return HC+u*(HA+off)
def slerp(a,b,t):
    w=math.acos(float(np.clip(a@b,-1,1))); return (np.outer(np.sin((1-t)*w),a)+np.outer(np.sin(t*w),b))/math.sin(w)
def combed(side,seed,n,wid,off,thick,jit):
    rr=np.random.default_rng(seed)
    for k in range(n):
        q=(k+.5)/n+(rr.uniform(-.5,.5)*jit/n); el=lerp(math.radians(80),math.radians(222),q)          # 中缝：从头顶前面绕到后颈
        s0=np.array([side*.004,math.sin(el),math.cos(el)]); s0=norm(s0); g1=norm((G[side]+[side*rr.uniform(-.004,.004),rr.uniform(-.004,.006),rr.uniform(-.006,.006)]-HC)/HA)
        t=np.linspace(0,1,26); U=slerp(s0,g1,t); lift=off*np.sin(np.pi*np.clip(t*1.02,0,1))**.6+rr.uniform(0,.0016); C=HC+U*(HA+lift[:,None]); end=G[side]-HC; r1=np.linalg.norm(end/HA); C=HC+(C-HC)*lerp(1,r1*.985,smooth(.62,1,t))[:,None]
        nn=norm((C-HC)/HA**2*1e-2); T_,N_,B_=frames(C,nn); w=wid*rr.uniform(.88,1.12)*np.clip(np.sin(np.pi*np.clip(.24+t*.62,0,1)),0,1)**.8*lerp(1,.62,smooth(.55,1,t)); h=thick*np.clip(np.sin(np.pi*np.clip(.10+t*.86,0,1)),.15,1)
        p,I,uv=tube(C,N_,B_,w,h,8); bk=float(smooth(140,175,math.degrees(el))); add(p,normals(p,I),np.stack([.08*k+.10*uv[:,0]+.03*side,lerp(.06,.62,bk)+lerp(.80,.24,bk)*uv[:,1]],1),[[('J_Bip_C_Head',1)]]*len(p),I,hairmat,'Combed')
for sd in (1,-1):
    combed(sd,11+sd,14,.0205,.0035,.0046,.5); combed(sd,31+sd,17,.0092,.0082,.0034,1.0); combed(sd,71+sd,8,.0030,.0108,.0016,1.6)
exec(open('build_cloth.py').read())
exec(open('build_braid.py').read())
exec(open('build_finish.py').read())
