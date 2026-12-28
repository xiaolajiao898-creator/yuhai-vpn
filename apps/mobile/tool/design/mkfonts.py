# App 用的字体：未来荧黑子集（常用字）+ Mona Sans 数字（去掉斜线零）
import os,copy,subprocess
from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
O='/home/claude/work/repo/apps/mobile/assets/fonts/'
gb=''.join(bytes([a,b]).decode('gb2312','ignore') for a in range(0xB0,0xF8) for b in range(0xA1,0xFF)); asc=''.join(map(chr,range(32,127)))+''.join(map(chr,range(0xA0,0x100))); pun='，。、；：？！“”‘’（）《》〈〉【】「」『』—…·•→←↑↓×÷✓℃％￥－～　﹣％＋＝／＆＠＃＊①②③④⑤⑥⑦⑧⑨⑩€£¥₮≥≤≈°'
hk='硏衞裏麪綫嘅咗冇喺啲嗰嚟佢哋唔係點邊度'
open('/tmp/appchars.txt','w').write(gb+asc+pun+hk)
for w,n in ((500,'Medium'),(700,'Bold'),(800,'ExtraBold')):
    o=O+'GlowSansSC-%s.otf'%n; subset.main(['/home/claude/work/fonts/GlowSansSC-Normal-%s.otf'%n,'--text-file=/tmp/appchars.txt','--output-file='+o,'--layout-features=kern,liga,locl,ccmp','--no-hinting','--desubroutinize','--name-IDs=*','--drop-tables+=DSIG']); print(n,os.path.getsize(o)//1024,'KB')
src='/home/claude/work/fonts/mona-src.woff2'
