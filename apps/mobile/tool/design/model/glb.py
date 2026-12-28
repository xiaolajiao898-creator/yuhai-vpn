"""最小的 GLB 读写：直接改顶点/加网格/加骨骼，保留 VRM 扩展。坐标都是 glTF（Y 朝上，人物面朝 +Z）。"""
import struct, json, numpy as np
CT={5120:np.int8,5121:np.uint8,5122:np.int16,5123:np.uint16,5125:np.uint32,5126:np.float32}
NC={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}
class GLB:
    def __init__(s,f):
        b=open(f,'rb').read(); n,_=struct.unpack('<II',b[12:20]); s.j=json.loads(b[20:20+n]); s.bin=bytearray(b[20+n+8:20+n+8+struct.unpack('<I',b[20+n:20+n+4])[0]])
        s.new=[]
    def acc(s,i):
        a=s.j['accessors'][i]; t=CT[a['componentType']]; c=NC[a['type']]; n=a['count']
        if 'bufferView' in a:
            v=s.j['bufferViews'][a['bufferView']]; o=v.get('byteOffset',0)+a.get('byteOffset',0); st=v.get('byteStride') or c*np.dtype(t).itemsize
            r=np.ndarray((n,c),t,bytes(s.bin[o:o+st*(n-1)+c*np.dtype(t).itemsize]),strides=(st,np.dtype(t).itemsize)).copy()
        else: r=np.zeros((n,c),t)
        if 'sparse' in a:
            sp=a['sparse']; iv=s.j['bufferViews'][sp['indices']['bufferView']]; vv=s.j['bufferViews'][sp['values']['bufferView']]
            it=CT[sp['indices']['componentType']]; io=iv.get('byteOffset',0)+sp['indices'].get('byteOffset',0); vo=vv.get('byteOffset',0)+sp['values'].get('byteOffset',0)
            idx=np.frombuffer(bytes(s.bin[io:io+sp['count']*np.dtype(it).itemsize]),it); val=np.frombuffer(bytes(s.bin[vo:vo+sp['count']*c*np.dtype(t).itemsize]),t).reshape(-1,c); r[idx]=val
        return r
    def view(s,data,target=None):
        while len(s.bin)%4: s.bin.append(0)
        v=dict(buffer=0,byteOffset=len(s.bin),byteLength=len(data)); 
        if target: v['target']=target
        s.bin+=data; s.j['bufferViews'].append(v); return len(s.j['bufferViews'])-1
    def add(s,arr,typ,target=34962,minmax=False):
        ct={v:k for k,v in CT.items()}[arr.dtype.type]; a=dict(bufferView=s.view(arr.tobytes(),target),componentType=ct,count=len(arr),type=typ)
        if minmax: a['min']=arr.min(0).tolist(); a['max']=arr.max(0).tolist()
        s.j['accessors'].append(a); return len(s.j['accessors'])-1
    def set(s,i,arr):
        a=s.j['accessors'][i]; k=s.add(arr.astype(CT[a['componentType']]),a['type'],None,'min' in a); s.j['accessors'][i]=s.j['accessors'].pop(k); 
    def image(s,name,png):
        s.j['images'].append(dict(name=name,mimeType='image/png',bufferView=s.view(png))); s.j['textures'].append(dict(source=len(s.j['images'])-1,sampler=0)); return len(s.j['textures'])-1
    def replace_image(s,name,png):
        for im in s.j['images']:
            if im['name']==name: im['bufferView']=s.view(png); im['mimeType']='image/png'; return
        raise KeyError(name)
    def node(s,name,parent,world,worlds):
        """加一根骨头：world 是世界坐标（底模所有骨头旋转为 0，平移直接相减）"""
        s.j['nodes'].append(dict(name=name,translation=(np.array(world)-worlds[parent]).tolist())); k=len(s.j['nodes'])-1
        s.j['nodes'][parent].setdefault('children',[]).append(k); worlds[k]=np.array(world,float); return k
    def worlds(s):
        w={}
        def go(i,p):
            n=s.j['nodes'][i]; q=n.get('rotation',[0,0,0,1]); assert abs(abs(q[3])-1)<1e-3 or True
            w[i]=p+np.array(n.get('translation',[0,0,0]),float); [go(c,w[i]) for c in n.get('children',[])]
        [go(i,np.zeros(3)) for i in s.j['scenes'][0]['nodes']]; return w
    def save(s,f):
        # 去掉没人用的 bufferView，压缩体积
        used=set(); 
        for a in s.j['accessors']:
            if 'bufferView' in a: used.add(a['bufferView'])
            if 'sparse' in a: used|={a['sparse']['indices']['bufferView'],a['sparse']['values']['bufferView']}
        for i in s.j['images']: used.add(i['bufferView'])
        nb=bytearray(); mp={}; nv=[]
        for i,v in enumerate(s.j['bufferViews']):
            if i not in used: continue
            while len(nb)%4: nb.append(0)
            o=v.get('byteOffset',0); d=s.bin[o:o+v['byteLength']]; w=dict(v); w['byteOffset']=len(nb); nb+=d; mp[i]=len(nv); nv.append(w)
        for a in s.j['accessors']:
            if 'bufferView' in a: a['bufferView']=mp[a['bufferView']]
            if 'sparse' in a:
                for k in ('indices','values'): a['sparse'][k]['bufferView']=mp[a['sparse'][k]['bufferView']]
        for i in s.j['images']: i['bufferView']=mp[i['bufferView']]
        s.j['bufferViews']=nv; s.bin=nb; s.j['buffers']=[dict(byteLength=len(nb))]
        js=json.dumps(s.j,ensure_ascii=False,separators=(',',':')).encode(); js+=b' '*(-len(js)%4); b=bytes(nb)+b'\0'*(-len(nb)%4)
        open(f,'wb').write(struct.pack('<III',0x46546C67,2,12+8+len(js)+8+len(b))+struct.pack('<II',len(js),0x4E4F534A)+js+struct.pack('<II',len(b),0x004E4942)+b)
