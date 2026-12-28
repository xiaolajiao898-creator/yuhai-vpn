"""给真正的 App 录像：时间由这里一格一格推，每格都等画面画完再拍，不丢帧、不靠电脑快慢。
python3 film.py <out.mp4> <脚本.json>
脚本: {"root":"out/rel","q":"account=active","w":390,"h":844,"dpr":2,"fps":30,"theme":"light","bar":true,"steps":[["wait",2.0],["tap",195,755],["wait",3],["go","/lines"]]}"""
import asyncio,sys,os,json,subprocess,time,functools,http.server,threading
from playwright.async_api import async_playwright
R='/home/claude/work/fl'
CLOCK='''(()=>{const RAF=requestAnimationFrame.bind(window),RST=setTimeout.bind(window);window.__shown=ms=>new Promise(r=>RST(()=>RAF(()=>RAF(()=>r())),ms));let now=0;const T0=%d,RD=Date,Q=new Map(),TM=new Map();let id=1;
class D extends RD{constructor(...a){a.length?super(...a):super(T0+now)}static now(){return T0+now}}
window.Date=D;performance.now=()=>now;
window.requestAnimationFrame=f=>{Q.set(++id,f);return id};window.cancelAnimationFrame=i=>Q.delete(i);
window.setTimeout=(f,ms=0,...a)=>{TM.set(++id,{f,a,at:now+Math.max(0,+ms||0)});return id};window.clearTimeout=i=>TM.delete(i);
window.setInterval=(f,ms=0,...a)=>{TM.set(++id,{f,a,at:now+Math.max(1,+ms||0),every:Math.max(1,+ms||0)});return id};window.clearInterval=i=>TM.delete(i);
window.__step=dt=>{const end=now+dt;for(let g=0;g<5000;g++){let k=null,b=null;for(const [i,t] of TM)if(t.at<=end&&(!b||t.at<b.at)){k=i;b=t}if(!b)break;now=Math.max(now,b.at);if(b.every)b.at+=b.every;else TM.delete(k);b.f(...b.a)}now=end;const L=[...Q.values()];Q.clear();for(const f of L)f(now);window.__tick&&window.__tick(now)};
window.__now=()=>now})()'''
UI='''(o=>{const d=document.createElement('div');d.style.cssText='position:fixed;inset:0;pointer-events:none;z-index:99999;font-family:YHBar,sans-serif';document.body.append(d);let t=[];
if(o.bar){const c=o.dark?'#EAF3F7':'#0B2233';d.innerHTML=`<div style="position:absolute;left:30px;top:15px;font:600 15px/18px YHBar;color:${c}">9:41</div><svg style="position:absolute;right:26px;top:17px" width="66" height="14" viewBox="0 0 66 14" fill="${c}"><rect x="0" y="9" width="3" height="4" rx="1"/><rect x="5" y="6.5" width="3" height="6.5" rx="1"/><rect x="10" y="3.5" width="3" height="9.5" rx="1"/><rect x="15" y="1" width="3" height="12" rx="1"/><path d="M30 12.6l-2.1-2.4a3.1 3.1 0 0 1 4.2 0zM24.3 6.3a8.3 8.3 0 0 1 11.4 0l-1.5 1.7a6 6 0 0 0-8.4 0zM21.4 3a12.6 12.6 0 0 1 17.2 0l-1.5 1.7a10.3 10.3 0 0 0-14.2 0z"/><rect x="43.6" y="1.6" width="18.8" height="10.8" rx="3" fill="none" stroke="${c}" stroke-width="1.2" opacity=".55"/><rect x="45.4" y="3.4" width="13" height="7.2" rx="1.6"/><rect x="63.4" y="5" width="1.8" height="4" rx=".9" opacity=".55"/></svg><div style="position:absolute;left:50%%;bottom:8px;width:128px;height:4.5px;margin-left:-64px;border-radius:3px;background:${c};opacity:.75"></div>`}
window.__dot=(x,y)=>{const e=document.createElement('div');e.style.cssText=`position:absolute;left:${x-22}px;top:${y-22}px;width:44px;height:44px;border-radius:50%%;background:rgba(11,34,51,.26);box-shadow:0 0 0 1.5px rgba(255,255,255,.55);opacity:0`;d.append(e);t.push([e,__now()])};
window.__tick=n=>{t=t.filter(([e,a])=>{const k=(n-a)/420;if(k>1){e.remove();return false}e.style.opacity=k<.2?k/.2:1-(k-.2)/.8;e.style.transform=`scale(${.7+.5*k})`;return true})}})(%s)'''
class H(http.server.SimpleHTTPRequestHandler):
    extensions_map={**http.server.SimpleHTTPRequestHandler.extensions_map,'.js':'text/javascript','.wasm':'application/wasm'}
    def log_message(self,*a): pass
async def main():
    out,S=sys.argv[1],json.load(open(sys.argv[2])); root=os.path.join(R,S.get('root','out/rel')); port=8600+os.getpid()%90
    s=http.server.ThreadingHTTPServer(('127.0.0.1',port),functools.partial(H,directory=root)); threading.Thread(target=s.serve_forever,daemon=True).start()
    fps=S.get('fps',30); D='/tmp/film_%d'%os.getpid(); os.makedirs(D,exist_ok=True); n=0; t0=time.time()
    async with async_playwright() as p:
        b=await p.chromium.launch(args=['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']); c=await b.new_context(viewport={'width':S['w'],'height':S['h']},device_scale_factor=S.get('dpr',2),color_scheme=S.get('theme','light'),locale='zh-CN',timezone_id='Asia/Kuala_Lumpur'); g=await c.new_page(); E=[]
        g.on('pageerror',lambda e:E.append(str(e)[:300])); await g.add_init_script(CLOCK%S.get('epoch',1766476860000)); bar=S.get('bar',True)
        q=S.get('q','')+('&top=47&bottom=26' if bar else '')+'&theme='+S.get('theme','light'); await g.goto(f'http://127.0.0.1:{port}/index.html?{q}',wait_until='load')
        async def step(ms,settle=1):
            await g.evaluate('d=>__step(d)',ms)
            for _ in range(settle): await g.evaluate('ms=>__shown(ms)',S.get('settle',26))
        for i in range(400):
            await step(33.34)
            if await g.evaluate("()=>!!document.querySelector('flutter-view,flt-glass-pane')") and i>S.get('boot',60): break
        await g.add_style_tag(content="@font-face{font-family:YHBar;src:url(assets/assets/fonts/YHNumerals-SemiBold.ttf)}"); await g.evaluate(UI%json.dumps(dict(bar=bar,dark=S.get('theme')=='dark')))
        await g.evaluate("()=>document.fonts.load('600 15px YHBar')")
        async def snap():
            nonlocal n
            await g.screenshot(path=f'{D}/{n:05d}.jpg',type='jpeg',quality=96); n+=1
        carry=0.0
        async def run(sec):
            nonlocal carry
            carry+=sec*fps; k=int(carry+1e-6); carry-=k
            for _ in range(k): await step(1000/fps); await snap()
        for st in S['steps']:
            k=st[0]
            if k=='wait': await run(st[1])
            elif k=='tap':
                await g.evaluate('([x,y])=>__dot(x,y)',st[1:3]); await run(.10); await g.mouse.move(st[1],st[2]); await g.mouse.down(); await run(.07); await g.mouse.up()
            elif k=='go': await g.evaluate('p=>{location.hash=p}','#'+st[1])
            elif k=='drag':
                x1,y1,x2,y2,sec=st[1:6]; await g.mouse.move(x1,y1); await g.mouse.down(); m=max(2,int(sec*fps))
                for i in range(1,m+1): e=i/m; e=1-(1-e)**2; await g.mouse.move(x1+(x2-x1)*e,y1+(y2-y1)*e); await run(1/fps)
                await g.mouse.up()
            elif k=='type':
                for ch in st[1]: await g.keyboard.type(ch); await run(.10)
        await b.close()
    subprocess.run(['ffmpeg','-y','-v','error','-framerate',str(fps),'-i',D+'/%05d.jpg','-vf','scale=trunc(iw/2)*2:trunc(ih/2)*2:out_color_matrix=bt709:out_range=tv,format=yuv420p','-c:v','libx264','-preset','slow','-crf',str(S.get('crf',17)),'-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-movflags','+faststart',out],check=True)
    print(out,n,'帧 %.1fs'%(n/fps),'%.1f MB'%(os.path.getsize(out)/1e6),'用时 %.0fs'%(time.time()-t0),'错误',E[:3],D)
asyncio.run(main())
