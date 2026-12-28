# ------------------------------------------------------------------ 眉毛加粗
bw_=prims['FaceBrow_00_FACE']; Pq=get(bw_,'POSITION').astype(float)
for sd in (1,-1):
    m=Pq[:,0]*sd>0; c=Pq[m]; xs=np.unique(c[:,0].round(4)); f=np.polyfit(c[:,0],c[:,1],2); mid=np.polyval(f,c[:,0]); Pq[m,1]=mid+(c[:,1]-mid)*2.1
g.set(bw_['attributes']['POSITION'],Pq)
# ------------------------------------------------------------------ 头整体放大（顶点、表情形变、头下面的骨头一起）
hb=R.name['J_Bip_C_Head']; piv=R.M[hb][:3,3].copy(); under=set()
def dn_(i):
    for c in j['nodes'][i].get('children',[]): under.add(c); dn_(c)
dn_(hb); headnames={j['nodes'][i]['name'] for i in under}|{'J_Bip_C_Head'}
def scale(P,wh): return P+(piv+(P-piv)*HEAD-P)*wh[:,None]
for mi,m in enumerate(j['meshes']):
    names=[j['nodes'][x]['name'] for x in j['skins'][j['nodes'][mi]['skin']]['joints']]; isH=np.array([n in headnames for n in names])
    for p in m['primitives']:
        P=get(p,'POSITION').astype(float); wh=(isH[get(p,'JOINTS_0').astype(int)]*get(p,'WEIGHTS_0').astype(float)).sum(1); g.set(p['attributes']['POSITION'],scale(P,wh))
        for t in p.get('targets',[]):
            if 'POSITION' in t: d=g.acc(t['POSITION']).astype(float); a=j['accessors'][t['POSITION']]; g.set(t['POSITION'],d*(1+(HEAD-1)*wh)[:,None])
for e in EX: wh=(np.array([n in headnames for n in jn])[e['J'].astype(int)]*e['W']).sum(1); e['P']=scale(e['P'].astype(float),wh).astype(np.float32)
for i in under: j['nodes'][i]['translation']=(np.array(j['nodes'][i]['translation'])*HEAD).tolist()
R.refresh()
# ------------------------------------------------------------------ 皮肤矩阵重算，新网格挂上去
for sk in j['skins'][:]:
    if sk is hs: continue
    ibm=np.stack([np.linalg.inv(R.M[x]).T.reshape(16) for x in sk['joints']]).astype(np.float32); sk['inverseBindMatrices']=g.add(ibm,'MAT4',None)
for n in ['J_Sec_Badge1_end']+['J_Sec_Skirt%02d_%d'%(c,r) for c in range(CH) for r in range(6)]+['J_Sec_Braid%s%d'%(t,i) for t in 'LR' for i in range(9)]: J(n)
hs['joints']=JT; hs['inverseBindMatrices']=g.add(np.stack([np.linalg.inv(R.M[x]).T.reshape(16) for x in JT]).astype(np.float32),'MAT4',None)
bymat={}
for e in EX: bymat.setdefault(e['mat'],[]).append(e)
prim=[]
for mat,L in bymat.items():
    off=np.cumsum([0]+[len(e['P']) for e in L]); cat=lambda k: np.concatenate([e[k] for e in L]); I=np.concatenate([e['I']+o for e,o in zip(L,off)])
    prim.append(dict(attributes=dict(POSITION=g.add(cat('P'),'VEC3',34962,True),NORMAL=g.add(cat('N'),'VEC3'),TEXCOORD_0=g.add(cat('UV'),'VEC2'),JOINTS_0=g.add(cat('J'),'VEC4'),WEIGHTS_0=g.add(cat('W'),'VEC4')),indices=g.add(I.astype(np.uint32).reshape(-1,1),'SCALAR',34963),material=mat))
j['meshes'].append(dict(name='Aili',primitives=prim)); j['nodes'].append(dict(name='Aili',mesh=len(j['meshes'])-1,skin=j['nodes'][2]['skin'])); j['scenes'][0]['nodes'].append(len(j['nodes'])-1)
# ------------------------------------------------------------------ 弹簧骨
sb=j['extensions']['VRMC_springBone']; dead={'J_Sec_Hair1_%02d'%k for k in (5,6,7,8,9,10)}
sb['springs']=[s for s in sb['springs'] if j['nodes'][s['joints'][0]['node']]['name'] not in dead]
for s in sb['springs']:
    n0=j['nodes'][s['joints'][0]['node']]['name']
    if n0 in('J_Sec_Hair1_11','J_Sec_Hair1_12'):
        for x in s['joints'][:-1]: x.update(stiffness=.7,gravityPower=.05,dragForce=.35)
def coll(node,shape): sb['colliders'].append(dict(node=R.name[node],shape=shape)); return len(sb['colliders'])-1
def loc(node,w): return (np.linalg.inv(R.M[R.name[node]])@np.r_[w,1])[:3].tolist()
def cap(node,a,b,r): return coll(node,dict(capsule=dict(offset=loc(node,a),tail=loc(node,b),radius=r)))
uc='J_Bip_C_UpperChest'; body=[cap(uc,(-.085,1.262,.012),(.085,1.262,.012),.052),cap(uc,(-.060,1.175,.030),(.060,1.175,.030),.074),cap('J_Bip_C_Chest',(-.055,1.085,.020),(.055,1.085,.020),.078),cap('J_Bip_C_Neck',(0,1.33,-.030),(0,1.40,-.020),.047)]
for s in 'LR':
    q=1 if s=='L' else -1; body+=[cap('J_Bip_%s_Shoulder'%s,(q*.045,1.300,-.004),(q*.120,1.282,-.004),.032),cap('J_Bip_%s_UpperArm'%s,R.pos('J_Bip_%s_UpperArm'%s),R.pos('J_Bip_%s_LowerArm'%s),.043)]
sb['colliderGroups'].append(dict(name='AiliBody',colliders=body)); GB=len(sb['colliderGroups'])-1
v=j['extensions']['VRMC_vrm']; v['firstPerson']['meshAnnotations'].append(dict(node=len(j['nodes'])-1,type='auto')); v['meta'].update(name='Aveline',version='1.0',authors=['宇海 / Yuhai (derived from VRM1_Constraint_Twist_Sample by pixiv Inc., shoes from Sendagaya Shino CC0)']); v['meta'].pop('thumbnailImage',None)
g.save('aili.vrm'); import os; print('saved',os.path.getsize('aili.vrm')//1024,'KB; new verts',sum(len(e['P']) for e in EX),'joints',len(JT))
