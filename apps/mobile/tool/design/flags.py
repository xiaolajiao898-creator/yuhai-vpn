import asyncio,os,re,base64
from playwright.async_api import async_playwright
S='/home/claude/work/npm/x_circle-flags-2.8.3/package/flags/'; O='/home/claude/work/repo/apps/mobile/assets/flags/'
async def m():
    L=[f for f in sorted(os.listdir(S)) if re.match(r'^[a-z]{2}\.svg$',f)]
    async with async_playwright() as p:
        b=await p.chromium.launch(); g=await b.new_page(); T=0
        for f in L:
            s=base64.b64encode(open(S+f,'rb').read()).decode()
            u=await g.evaluate('''async s=>{const i=new Image();i.src='data:image/svg+xml;base64,'+s;await i.decode();const c=document.createElement('canvas');c.width=c.height=96;const x=c.getContext('2d');x.imageSmoothingQuality='high';x.drawImage(i,0,0,96,96);return c.toDataURL('image/webp',.86)}''',s)
            d=base64.b64decode(u.split(',')[1]); T+=len(d); open(O+f[:2]+'.webp','wb').write(d)
        print(len(L),T//1024,'KB'); await b.close()
asyncio.run(m())
