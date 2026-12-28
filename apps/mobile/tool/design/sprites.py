"""python3 sprites.py 片段... → /home/claude/work/sprites/<片段>/格.png + meta.json   DRY=1 只数不画"""
import asyncio,base64,io,json,os,subprocess,sys,time,shutil
from PIL import Image
from playwright.async_api import async_playwright
from shot import serve
O=os.environ.get('OUT','/home/claude/work/sprites'); K=float(os.environ.get('K','3.3')); AA=2; DRY=os.environ.get('DRY'); E='/home/claude/work/3d/viewer/node_modules'
AT=[0,2.4,4.0,6.8,8.0]          # 待机的不同时刻出发：看旁边、踮脚、歪头笑、看天
async def main(L):
    tag=str(os.getpid()); subprocess.run([E+'/.bin/esbuild','job.js','--bundle','--loader:.glsl=text','--loader:.svg=text','--loader:.wasm=binary','--outfile=job.%s.js'%tag,'--log-level=error'],env={**os.environ,'NODE_PATH':E},check=True); open('job.%s.html'%tag,'w').write('<!doctype html><meta charset="utf-8"><body><script src="job.%s.js"></script>'%tag)
    port=8600+os.getpid()%90; serve(port)
    async with async_playwright() as p:
        b=await p.chromium.launch(args=['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']); g=await b.new_page(viewport={'width':400,'height':500}); g.on('pageerror',lambda e:print('E',e)); g.on('console',lambda m:print('C',m.text[:300]) if m.type=='error' else None); await g.goto('http://127.0.0.1:%d/job.%s.html'%(port,tag)); await g.evaluate('async([k,at])=>{window.J=await Job.make(k);J.AT=at}',[1 if DRY else K*AA,AT])
        for n in L:
            t=time.time(); await g.evaluate('n=>J.start(n)',n); d=O+'/'+n; T=[]; F=[]; D=[]
            if not DRY: shutil.rmtree(d,ignore_errors=True); os.makedirs(d)
            while True:
                r=await g.evaluate('d=>J.next(d)',not DRY)
                if r is None: break
                T.append(r['i']); F.append(r['feet']); D.append(r['d'])
                if not DRY: im=Image.open(io.BytesIO(base64.b64decode(r['png']))).convert('RGBA').convert('RGBa').reduce(AA).convert('RGBA'); im.save('%s/%04d.png'%(d,r['i']),compress_level=1)
            m=await g.evaluate('()=>({total:J.i,at:J.at,name:J.nm})'); m.update(ticks=T,feet=F,K=K); 
            if not DRY: json.dump(m,open(d+'/meta.json','w'))
            print(n,m['total'],'格',len(T),'帧','接',m['name'],round(m['at'],3),'最大一步 %.0f px'%max(x for x in D if x<999),'%.0fs'%(time.time()-t),flush=True)
        await b.close()
    os.remove('job.%s.js'%tag); os.remove('job.%s.html'%tag)
if __name__=='__main__': asyncio.run(main(sys.argv[1:]))
