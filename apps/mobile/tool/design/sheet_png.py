"""看渲好的帧：python3 sheet_png.py 目录 动作 输出 [起:止:步(第几张)] [列] [缩放] [x0,y0,x1,y1 比例]"""
import sys,os,json
from PIL import Image,ImageDraw
d,n,out=sys.argv[1:4]; T=json.load(open(f'{d}/{n}/meta.json'))['ticks'] if os.path.exists(f'{d}/{n}/meta.json') else sorted(int(f[:4]) for f in os.listdir(f'{d}/{n}') if f.endswith('.png'))
sl=slice(*[int(v) if v else None for v in sys.argv[4].split(':')]) if len(sys.argv)>4 else slice(None); cols=int(sys.argv[5]) if len(sys.argv)>5 else 10; z=float(sys.argv[6]) if len(sys.argv)>6 else 1; bx=[float(v) for v in sys.argv[7].split(',')] if len(sys.argv)>7 else [.2,.12,.8,.96]
I=[]
for t in T[sl]:
    im=Image.open(f'{d}/{n}/{t:04d}.png'); w,h=im.size; im=im.crop((int(bx[0]*w),int(bx[1]*h),int(bx[2]*w),int(bx[3]*h)))
    if z!=1: im=im.convert('RGBa').resize((int(im.width*z),int(im.height*z)),Image.LANCZOS).convert('RGBA')
    bg=Image.new('RGBA',im.size,(206,226,236,255)); bg.alpha_composite(im); im=bg.convert('RGB'); ImageDraw.Draw(im).text((3,2),str(t),fill=(200,0,0)); I.append(im)
w,h=I[0].size; S=Image.new('RGB',(cols*(w+3),((len(I)-1)//cols+1)*(h+3)),(70,70,70)); [S.paste(m,(j%cols*(w+3),j//cols*(h+3))) for j,m in enumerate(I)]; S.save(out); print(S.size,len(I))
