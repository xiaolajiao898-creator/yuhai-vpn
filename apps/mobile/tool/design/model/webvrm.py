"""网页版模型：贴图转 WebP、缩小、去掉法线贴图，体积从 14 MB 降到几 MB"""
from glb import *; from PIL import Image; import io, sys, os
g=GLB('aili.vrm'); j=g.j; used=set()
for m in j['materials']:
    m.pop('normalTexture',None); x=m['extensions']['VRMC_materials_mtoon']
    for k in ('matcapTexture','rimMultiplyTexture','uvAnimationMaskTexture'): x.pop(k,None)
    for t in (m['pbrMetallicRoughness'].get('baseColorTexture'),m.get('emissiveTexture'),x.get('shadeMultiplyTexture'),x.get('outlineWidthMultiplyTexture')):
        if t: used.add(j['textures'][t['index']]['source'])
LIM={'Body_00':1024,'Face_00':1024,'Tops_01':1024,'Hair_00':512,'Badge_CLOTH':600,'EyeIris_00':1024}
for i,im in enumerate(j['images']):
    v=j['bufferViews'][im['bufferView']]; d=bytes(g.bin[v.get('byteOffset',0):v.get('byteOffset',0)+v['byteLength']]); p=Image.open(io.BytesIO(d))
    if i not in used: p=Image.new('RGB',(4,4))
    p=p.convert('RGBA' if p.mode in('RGBA','LA','P') else 'RGB'); L=LIM.get(im.get('name'),512); s=min(1,L/p.width)
    if im.get('name')=='Tops_01': s=1
    p=p.resize((max(1,round(p.width*s)),max(1,round(p.height*s))),Image.LANCZOS) if s<1 else p; b=io.BytesIO(); p.save(b,'WEBP',quality=90,method=6); im['bufferView']=g.view(b.getvalue()); im['mimeType']='image/webp'
g.save('aili.web.vrm'); print(os.path.getsize('aili.web.vrm')//1024,'KB')
