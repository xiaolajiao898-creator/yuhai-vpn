import json,re,os
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import parse_path
A='/home/claude/work/npm/core/package/assets/'; APP='/home/claude/work/repo/apps/mobile/'
base=list(json.load(open('/home/claude/work/app/icons.json')))
extra='arrow-square-out file-text telegram-logo identification-card hourglass hourglass-medium arrow-counter-clockwise clock-countdown cloud-slash caret-up user-plus coins calendar-blank link arrows-left-right headset circle-notch prohibit shield-slash shield-warning:f lock-key:f x-circle:f info:f package shield-star floppy-disk envelope-simple globe list-magnifying-glass cloud-arrow-down user-switch arrow-down-left arrow-up-right lifebuoy sparkle:f trophy'.split()
N=sorted(set(base+extra)); order=['.notdef']; cmap={}; glyphs={}; adv={}
p=TTGlyphPen(None); glyphs['.notdef']=p.glyph(); adv['.notdef']=(1024,0); D=[]
for i,n in enumerate(N):
    k,f=(n.split(':')+[''])[:2]; w='fill' if f=='f' else 'bold'; s=open(f'{A}{w}/{k}-{w}.svg').read(); assert not re.search(r'<(circle|rect|polygon|line|polyline|ellipse)',s),n
    tp=TTGlyphPen(None); q=Cu2QuPen(tp,0.8,reverse_direction=True); t=TransformPen(q,(4,0,0,-4,0,896))
    for d in re.findall(r' d="([^"]+)"',s): parse_path(d,t)
    g='i%d'%i; order.append(g); glyphs[g]=tp.glyph(); adv[g]=(1024,0); cmap[0xE000+i]=g; c=re.sub(r'-(\w)',lambda m:m[1].upper(),k)+('Fill' if f else ''); D.append((c,0xE000+i,n))
fb=FontBuilder(1024,isTTF=True); fb.setupGlyphOrder(order); fb.setupCharacterMap(cmap); fb.setupGlyf(glyphs); gt=fb.font['glyf']; fb.setupHorizontalMetrics({k:(v[0],getattr(gt[k],'xMin',0) or 0) for k,v in adv.items()}); fb.setupHorizontalHeader(ascent=896,descent=-128); fb.setupNameTable(dict(familyName='YhIcons',styleName='Regular',copyright='Phosphor Icons, MIT License, Copyright (c) 2023 Phosphor Icons')); fb.setupOS2(sTypoAscender=896,sTypoDescender=-128,usWinAscent=896,usWinDescent=128); fb.setupPost(); os.makedirs(APP+'assets/fonts',exist_ok=True); fb.save(APP+'assets/fonts/YhIcons.ttf')
kw={'path':'pathLine','list':'listLines','key':'keyIcon'}
os.makedirs(APP+'lib/ui',exist_ok=True)
open(APP+'lib/ui/icons.dart','w').write("// 由 tool/design/mkicons.py 生成，不要手改。图标来自 Phosphor Icons（MIT，见 assets/fonts/Phosphor-LICENSE.txt）。\nimport 'package:flutter/widgets.dart';\n\nabstract final class YhIcons {\n  static const _family = 'YhIcons';\n\n"+''.join("  static const %s = IconData(0x%x, fontFamily: _family); // %s\n"%(kw.get(c,c),u,n) for c,u,n in D)+"}\n")
print(len(D),os.path.getsize(APP+'assets/fonts/YhIcons.ttf')//1024,'KB')
