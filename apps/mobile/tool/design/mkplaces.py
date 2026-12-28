import json,glob
from shapely.geometry import shape,Polygon,MultiPolygon
from shapely.ops import polylabel
T=json.load(open('/home/claude/work/npm/wa/package/countries-50m.json')); tr=T['transform']; S,TR=tr['scale'],tr['translate']
A=[]
for a in T['arcs']:
    x=y=0; o=[]
    for d in a: x+=d[0]; y+=d[1]; o.append((x*S[0]+TR[0],y*S[1]+TR[1]))
    A.append(o)
def ring(r):
    o=[]
    for i in r: p=A[i] if i>=0 else A[~i][::-1]; o+=p if not o else p[1:]
    return o
codes={str(c[2]).zfill(3):c[0] for c in json.load(open('/home/claude/work/npm/iso/package/codes.json'))}
M={}
for g in T['objects']['countries']['geometries']:
    P=[g['arcs']] if g['type']=='Polygon' else g.get('arcs',[]); L=[]
    for p in P:
        q=Polygon(ring(p[0]))
        if not q.is_valid: q=q.buffer(0)
        L+= [q] if q.geom_type=='Polygon' else list(q.geoms)
    if not L or 'id' not in g: continue
    b=max(L,key=lambda q:q.area); c=polylabel(b,tolerance=.2) if b.area>.3 else b.centroid; k=codes.get(str(g['id']).zfill(3))
    if k and (k not in M): M[k]=(c.y,c.x)
O=dict(US=(38.9,-94.6),CA=(43.7,-79.4),RU=(55.75,37.6),AU=(-33.9,151.2),BR=(-23.5,-46.6),CN=(31.2,121.5),IN=(19.1,72.9),AR=(-34.6,-58.4),CL=(-33.4,-70.7),NO=(59.9,10.7),SE=(59.3,18.1),FI=(60.2,24.9),JP=(35.7,139.7),ID=(-6.2,106.8),TR=(41.0,28.9),ZA=(-26.2,28.0),EG=(30.0,31.2),NG=(6.5,3.4),MX=(19.4,-99.1),GB=(51.5,-.1),FR=(48.9,2.4),DE=(50.1,8.7),ES=(40.4,-3.7),IT=(45.5,9.2),PL=(52.2,21.0),UA=(50.5,30.5),KR=(37.6,127.0),TW=(25.0,121.5),HK=(22.3,114.2),MO=(22.2,113.5),SG=(1.35,103.8),MY=(3.1,101.7),TH=(13.8,100.5),VN=(21.0,105.8),PH=(14.6,121.0),NZ=(-36.9,174.8),AE=(25.2,55.3),SA=(24.7,46.7),IL=(32.1,34.8),KZ=(43.2,76.9),IR=(35.7,51.4),PK=(24.9,67.0),NL=(52.4,4.9),PE=(-12.0,-77.0),CO=(4.7,-74.1),GL=(64.2,-51.7))
M.update(O); L=sorted(M.items())
open('/home/claude/work/repo/apps/mobile/lib/ui/stage/places.dart','w').write("// 由 tool/design/mkplaces.py 生成，不要手改。各国线路在星球上的落脚点（纬度、经度），只用来画画面。\n// 由 Natural Earth 国界（公有领域）算出；大国改用主要机房所在城市。\nconst countryPlaces = <String, (double, double)>{\n"+''.join("  '%s': (%.1f, %.1f),\n"%(k,v[0],v[1]) for k,v in L)+"};\n"); print(len(L),[k for k in ('CH','LU','IS','BE','AT','KH','MM','LA','BD','RO') if k in M], M['CH'],M['KH'])
