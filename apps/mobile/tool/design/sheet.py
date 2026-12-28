"""一段动作的连拍：python3 sheepreview.py 动作 起:止:步(60分之一秒) 输出 [K] [列]"""
import asyncio,base64,io,json,os,subprocess,sys
from PIL import Image,ImageDraw
from playwright.async_api import async_playwright
from shot import serve
E='/home/claude/work/3d/viewer/node_modules'
subprocess.run([E+'/.bin/esbuild','preview.js','--bundle','--loader:.glsl=text','--loader:.svg=text','--loader:.wasm=binary','--outfile=preview.bundle.js','--log-level=error'],env={**os.environ,'NODE_PATH':E},check=True)
C={'look':(None,'look'),'idle':(None,None),'hi':(None,'hi'),'start':(None,'go'),'bye':(None,'bye'),'run':('run',None),'arrive':('run','on'),'stop':('run','stop'),'oops':('run','oops')}
async def main():
    n=sys.argv[1]; a,z,st=map(int,sys.argv[2].split(':')); out=sys.argv[3]; K=float(sys.argv[4]) if len(sys.argv)>4 else 1.6; cols=int(sys.argv[5]) if len(sys.argv)>5 else 9; BOX=json.loads(os.environ.get('BOX','[78,60,250,398]'))
    port=8950+os.getpid()%40; serve(port); I=[]
    async with async_playwright() as p:
        b=await p.chromium.launch(args=['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']); g=await b.new_page(viewport={'width':400,'height':500}); g.on('pageerror',lambda e:print('E',e)); await g.goto('http://127.0.0.1:%d/preview.html'%port); await g.evaluate('async([k,o])=>{window.A=await Actor.make(k*2,{shadow:false});await dress(o)}',[K,json.loads(os.environ.get('OPT','{}'))])
        s,c=C[n]; await g.evaluate("s=>{s==='run'?A.running(4):A.idle(.2)}",s)
        if c: await g.evaluate('c=>A.act(c)',c)
        o=await g.evaluate('n=>A.plan(n).map(v=>v.map(x=>Math.round(x*573)/10))',z); print('手臂让开(度) 左 %.1f 右 %.1f'%(max(v[0] for v in o),max(v[1] for v in o)))
        for i in range(z):
            if i>=a and (i-a)%st==0:
                im=Image.open(io.BytesIO(base64.b64decode(await g.evaluate('()=>A.shot()')))).convert('RGBA').convert('RGBa').reduce(2).convert('RGBA'); bg=Image.new('RGBA',im.size,(206,226,236,255)); bg.alpha_composite(im); im=bg.convert('RGB').crop([round(v*K) for v in BOX]); ImageDraw.Draw(im).text((3,2),'%d'%i,fill=(200,0,0)); I.append(im)
            await g.evaluate('()=>A.tick(1/60)')
        await b.close()
    w,h=I[0].size; S=Image.new('RGB',(cols*(w+3),((len(I)-1)//cols+1)*(h+3)),(70,70,70)); [S.paste(m,(j%cols*(w+3),j//cols*(h+3))) for j,m in enumerate(I)]; S.save(out); print(S.size)
asyncio.run(main())
