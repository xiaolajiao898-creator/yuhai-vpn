"""半身画面（第十轮画质）：think 循环、point 静帧。DRY=1 只出预览到 /tmp/w"""
import asyncio,base64,io,os,json,struct,subprocess
from PIL import Image
from playwright.async_api import async_playwright
from shot import serve,plug
E='/home/claude/work/3d/viewer/node_modules'; A=os.environ.get('OUT','/home/claude/work/repo/apps/mobile/assets/aili/'); K=2.1; AA=2; DRY=os.environ.get('DRY')
subprocess.run([E+'/.bin/esbuild','preview.js','--bundle','--loader:.glsl=text','--loader:.svg=text','--loader:.wasm=binary','--outfile=bust.bundle.js','--log-level=error'],env={**os.environ,'NODE_PATH':E},check=True); open('bust.html','w').write('<!doctype html><meta charset="utf-8"><body><script src="bust.bundle.js"></script>')
async def shot(g):
    u=await g.evaluate('()=>A.shot()'); return plug(Image.open(io.BytesIO(base64.b64decode(u))).convert('RGBA').convert('RGBa').reduce(AA).convert('RGBA'))
def enc(im,q=66):
    b=io.BytesIO(); im.save(b,'WEBP',quality=q,alpha_quality=80,method=6); return b.getvalue()
async def m():
    serve(8898)
    async with async_playwright() as p:
        b=await p.chromium.launch(args=['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']); g=await b.new_page(viewport={'width':500,'height':500}); g.on('pageerror',lambda e:print('E',e)); await g.goto('http://127.0.0.1:8898/bust.html')
        W,H,FX,FY,PH=300,214,150,646,640
        await g.evaluate('async o=>{window.A=await Actor.make(o.k,o);await dress({})}',dict(k=K*AA,w=W,h=H,feet=[FX,FY],ph=PH,shadow=False,yaw=.05))
        await g.evaluate("()=>{A.idleAt(0);A.ty=.05;A.a.play('think',{fade:.3});for(let i=0;i<600;i++)A.tick(1/60);A.a.t=0}")
        F=[]
        for i in range(3 if DRY else 75): 
            F.append(await shot(g)); await g.evaluate('n=>{for(let i=0;i<n;i++)A.tick(1/60)}',90 if DRY else 4)
        if DRY: [f.save('/tmp/w/think%d.png'%i) for i,f in enumerate(F)]
        else:
            L=[enc(f) for f in F]; h=json.dumps(dict(fps=15,loop=True,w=F[0].width,h=F[0].height,fx=FX*K,fy=FY*K,ph=PH*K,next=None,at=0,sizes=[len(e) for e in L]),separators=(',',':')).encode(); open(A+'think.bin','wb').write(struct.pack('<I',len(h))+h+b''.join(L)); print('think',F[0].size,'%.2f MB'%(sum(map(len,L))/1048576),flush=True)
        await g.evaluate("()=>{A.stage.r.dispose()}")
        W,H,FX,FY,PH=450,240,172,654,640
        await g.evaluate('async o=>{window.A=await Actor.make(o.k,o);await dress({})}',dict(k=2.2*AA,w=W,h=H,feet=[FX,FY],ph=PH,shadow=False))
        await g.evaluate("()=>{A.idleAt(0);A.ty=A.yaw=-.05;A.a.play('point',{fade:.001});A.a.t=0;for(let i=0;i<75;i++)A.tick(1/60)}"); im=await shot(g)
        if DRY: im.save('/tmp/w/point.png')
        else: open(A+'point.webp','wb').write(enc(im,82)); print('point',im.size,os.path.getsize(A+'point.webp')//1024,'KB')
        await b.close()
asyncio.run(m())
