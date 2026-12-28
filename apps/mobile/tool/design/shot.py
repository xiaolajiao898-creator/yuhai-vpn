import http.server,threading,functools,sys,asyncio
from playwright.async_api import async_playwright
class Q(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*a): pass
def serve(port,root='/home/claude/work/app'):
    s=http.server.ThreadingHTTPServer(('127.0.0.1',port),functools.partial(Q,directory=root)); threading.Thread(target=s.serve_forever,daemon=True).start()
def plug(im):
    """补针孔：两缕头发的接缝偶尔漏出一两个半透明的点，放大了像白点。只补四周 7×7 一圈全不透明的，别的缝不动。"""
    import cv2,numpy as np; from PIL import Image
    a=np.asarray(im).copy(); A=a[...,3]; k=np.zeros((7,7),np.uint8); k[0]=k[-1]=1; k[:,0]=k[:,-1]=1; bad=(cv2.erode((A>=250).astype(np.uint8),k)==1)&(A<250)
    for y,x in zip(*np.where(bad)): w=a[max(0,y-3):y+4,max(0,x-3):x+4]; a[y,x,:3]=np.median(w[w[...,3]>=250][:,:3],0)
    a[bad,3]=255; plug.n+=int(bad.sum()); return Image.fromarray(a)
plug.n=0
async def shoot(out,js,vw,vh,dpr=1.0,port=8811,wait=400):
    serve(port)
    async with async_playwright() as p:
        b=await p.chromium.launch(args=['--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']); g=await b.new_page(viewport={'width':vw,'height':vh},device_scale_factor=dpr); g.on('pageerror',lambda e:print('E',e)); g.on('console',lambda x:print('C',x.text[:300]) if x.type=='error' else None)
        await g.goto('http://127.0.0.1:%d/index.html'%port); await g.evaluate(js); await g.evaluate('document.fonts.ready'); await g.wait_for_timeout(wait); await g.screenshot(path=out,type='jpeg' if out.endswith('jpg') else 'png',**({'quality':90} if out.endswith('jpg') else {})); await b.close()
if __name__=='__main__': asyncio.run(shoot(sys.argv[1],open(sys.argv[2]).read(),int(sys.argv[3]),int(sys.argv[4]),float(sys.argv[5]) if len(sys.argv)>5 else 1))
