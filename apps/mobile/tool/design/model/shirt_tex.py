"""上衣贴图：和原来一样的青柠 Polo，领口的 V 字挖空（露出真的脖子），滚边、车线更细"""
import math,numpy as np; from PIL import Image,ImageDraw,ImageFilter
LIME=(178,216,58); NAVY=(21,46,68)
src=np.asarray(Image.open('/home/claude/work/3d/build/tex/Tops_01.png').convert('L')).astype(float)/250; W,H=1024,2048; S=2; im=Image.new('RGB',(W*S,H*S),LIME); d=ImageDraw.Draw(im); k=1024/700*S; p=lambda x,y:(x*k,y*k)
for oy in (0,700):
    for sx in (1,-1):
        X=lambda x: x if sx>0 else 700-x
        d.polygon([p(X(14),oy+172),p(X(47),oy+182),p(X(94),oy+312),p(X(54),oy+334)],fill=NAVY); d.line([p(X(50.5),oy+178),p(X(98.0),oy+314)],fill=(214,240,120),width=int(1.5*k))
        d.line([p(X(56),oy+178),p(X(103.5),oy+314)],fill=(158,194,48),width=int(.7*k))
    d.line([p(150,oy+561),p(550,oy+561)],fill=(158,194,48),width=int(.8*k)); d.line([p(150,oy+564.4),p(550,oy+564.4)],fill=(158,194,48),width=int(.8*k))
d.polygon([p(336.5,160),p(363.5,160),p(363.5,262),p(336.5,262)],fill=NAVY); d.line([p(336.5,262),p(363.5,262)],fill=(12,30,46),width=int(1.2*k)); d.line([p(339,176),p(339,259),p(361,259),p(361,176)],fill=(38,70,98),width=int(.7*k))
for y in (222,246): d.ellipse((*p(350-4,y-4),*p(350+4,y+4)),fill=(196,214,220),outline=(10,26,40),width=2); [d.ellipse((*p(350+a-.7,y+b-.7),*p(350+a+.7,y+b+.7)),fill=(60,84,100)) for a in(-1.3,1.3) for b in(-1.3,1.3)]
cx,cy,s=411,246,17; d.rounded_rectangle((*p(cx-s,cy-s),*p(cx+s,cy+s)),radius=int(7*k),outline=(150,190,46),width=int(1.1*k))
for q in (-1,0,1):
    pts=[p(cx-s*.62+s*1.24*t,cy+q*s*.40-math.sin(t*2*math.pi)*s*.15) for t in np.linspace(0,1,40)]; d.line(pts,fill=(24,44,38),width=int(3.0*k),joint='curve'); [d.ellipse((x-1.5*k,y-1.5*k,x+1.5*k,y+1.5*k),fill=(24,44,38)) for x,y in (pts[0],pts[-1])]
im=im.resize((W,H),Image.LANCZOS); sh=np.clip(src,0,1.)[...,None]; sh=1-(1-sh)*.9; a=Image.new('L',(W*S,H*S),255); ImageDraw.Draw(a).polygon([p(326,120),p(374,120),p(352.5,203),p(347.5,203)],fill=0); a=a.resize((W,H),Image.LANCZOS)
out=Image.fromarray((np.asarray(im)*sh.clip(.6,1)).astype(np.uint8)).convert('RGBA'); out.putalpha(a); out.save('tex10/tops.png'); print(out.size)
