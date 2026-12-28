"""手和小臂有没有穿过辫子：按成品同样的走法，每 1/60 秒量一次。
python3 hits.py [-l] [-old] [动作…]   -l 列出辫子前后挪了多少（毫米，每 3 格一个）；-old 不挪，看原来的情况"""
import asyncio,os,subprocess,sys
from playwright.async_api import async_playwright
from shot import serve
E='/home/claude/work/3d/viewer/node_modules'
JS='''async n=>{J.start(n);const s=J.A.a.sim,V=s.wind.constructor,O=[];
const clos=(p,q,a,b)=>{let m=9,mt=0,mk=0;const x=new V(),y=new V();for(let i=0;i<=8;i++){x.lerpVectors(p,q,i/8);const ab=y.copy(b).sub(a),k=Math.max(0,Math.min(1,x.clone().sub(a).dot(ab)/(ab.lengthSq()||1e-9))),d=x.distanceTo(new V().copy(a).addScaledVector(ab,k));if(d<m){m=d;mt=i/8;mk=k}}return [m,mt,mk]};
J.see=(i,D)=>{const o=[];s.vrm.scene.updateMatrixWorld(true);s.limbs.forEach(L=>s.caps(L));for(let k=0;k<2;k++)s.limbs[k].forEach((c,ci)=>{for(let x=0;x<2;x++){const b=s.br[x];for(let j=3;j<9;j++){const [d,t,u]=clos(b[j-1].p,b[j].p,c.wa,c.wz);const rb=(j===8?(t<.1?.0165:t<.35?.0235:t<.6?.0260:t<.85?.0210:.0105):.0264-.0011*(j-2))*.90,ra=c.ra+(c.rz-c.ra)*u;const g=rb+ra-d;if(g>.003)o.push([k,ci,x,j,+g.toFixed(4)])}}});O.push([i,o,D||[0,0]])};
while(await J.next(false));J.see=null;return O}'''
async def main():
    W=[a for a in sys.argv[1:] if a[0]!='-'] or ['run','start','arrive','stop','oops','hi','bye','look','idle']; tag='h%d'%os.getpid()
    subprocess.run([E+'/.bin/esbuild','job.js','--bundle','--loader:.glsl=text','--loader:.svg=text','--loader:.wasm=binary','--outfile=job.%s.js'%tag,'--log-level=error'],env={**os.environ,'NODE_PATH':E},check=True); open('job.%s.html'%tag,'w').write('<!doctype html><meta charset="utf-8"><body><script src="job.%s.js"></script>'%tag)
    port=8900+os.getpid()%80; serve(port)
    async with async_playwright() as p:
        b=await p.chromium.launch(args=['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']); g=await b.new_page(); g.on('pageerror',lambda e:print('E',e)); await g.goto(f'http://127.0.0.1:{port}/job.{tag}.html'); await g.evaluate('async at=>{window.J=await Job.make(1,{cloth:0});J.AT=at}',[0,2.4,4.0,6.8,8.0])
        if '-old' in sys.argv: await g.evaluate('()=>{J.A.lanes=(n,o)=>{const s=J.A.a.sim;if(!s.eye)s.eye=new s.wind.constructor(0,1,9);return Array.from({length:400},()=>[0,0])}}')
        for n in W:
            O=await g.evaluate(JS,n); T=[]; G=[]
            for i,o,D in O:
                if o: w=max(o,key=lambda x:x[4]); T.append((i,'左右'[w[0]]+('小臂' if w[1]==0 else '手掌' if w[1]<3 else '手指'),'左右'[w[2]]+'辫%d'%w[3],w[4]*1000))
            for t in T:
                if G and t[0]-G[-1][-1][0]<=2: G[-1].append(t)
                else: G.append([t])
            far=max(max(abs(d) for d in x[2]) for x in O); v=max(max(abs(p-q) for p,q in zip(O[i][2],O[i-1][2])) for i in range(1,len(O)))
            print(n,len(O),'格','没有穿' if not G else '共 %d 格穿了'%len(T),'  辫子最多挪 %.0f 毫米，一格最多 %.0f 毫米'%(far*1000,v*1000))
            for x in G: m=max(x,key=lambda t:t[3]); print('   第 %d~%d 格  最深 %.0f 毫米（第 %d 格 %s %s）'%(x[0][0],x[-1][0],m[3],m[0],m[1],m[2]))
            if '-l' in sys.argv: print('      左辫',' '.join('%d'%round(x[2][0]*1000) for x in O[::3])); print('      右辫',' '.join('%d'%round(x[2][1]*1000) for x in O[::3]))
        await b.close()
    os.remove('job.%s.js'%tag); os.remove('job.%s.html'%tag)
asyncio.run(main())
