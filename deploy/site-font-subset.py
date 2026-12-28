#!/usr/bin/env python3
"""重新裁剪官网字体 apps/website/public/assets/fonts/*.woff2。

官网和 App 用同一套字：Glow Sans SC（SIL OFL 1.1，没有保留字体名）和 YH Numerals。
整套太大，这里只留下官网页面和脚本里实际出现的字，外加英文、数字和常用标点。
改了官网的字以后，在仓库根目录运行（约 10 秒）：
    cd apps/website && npm run build && cd ../.. && python3 deploy/site-font-subset.py
依赖：pip install fonttools brotli。漏跑的话，npm run check:csp 会指出缺了哪些字；
缺的字浏览器会用系统字体显示，不影响阅读。
"""
import glob
import html
import json
import os
import re
import shutil
from html.parser import HTMLParser

from fontTools import subset

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(REPO, 'apps/website')
FONTS = os.path.join(REPO, 'apps/mobile/assets/fonts')
OUT = os.path.join(SITE, 'public/assets/fonts')
ASCII = ''.join(map(chr, range(0x20, 0x7f)))
PUNCT = '，。！？、：；「」『』（）《》【】·—…“”‘’→←↓↑×％￥～©'


def site_text():
    """页面正文、脚本里的提示，还有服务端会原样显示在网页上的错误提示。"""
    text = set(ASCII + PUNCT)
    pages = glob.glob(os.path.join(SITE, 'dist/**/*.html'), recursive=True)
    if not pages:
        raise SystemExit('先构建官网：cd apps/website && npm run build')
    for page in pages:
        with open(page, encoding='utf-8') as f:
            text.update(html.unescape(f.read()))
    sources = glob.glob(os.path.join(SITE, 'public/assets/*.js')) + glob.glob(
        os.path.join(REPO, 'server/internal/account/web*.go')) + [
            os.path.join(REPO, 'server/internal/httpx/envelope.go')]
    for path in sources:
        if path.endswith('_test.go'):
            continue
        with open(path, encoding='utf-8') as f:
            body = re.sub(r'(?m)^\s*//.*$', '', f.read())
        text.update(body)
    return ''.join(sorted(c for c in text if c.isprintable()))


class Heavy(HTMLParser):
    """挑出用最粗一档显示的字：标题、品牌名、按钮、用户中心的数字。"""

    TAGS, CLASSES = {'h1', 'h2', 'h3'}, {'brand', 'btn', 'dl-btn', 'stats'}
    VOID = {'meta', 'link', 'img', 'input', 'br', 'source', 'path', 'rect'}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.stack, self.text = [], set()

    def handle_starttag(self, tag, attrs):
        if tag not in self.VOID:
            names = set((dict(attrs).get('class') or '').split())
            self.stack.append((tag, tag in self.TAGS or bool(names & self.CLASSES)))

    def handle_endtag(self, tag):
        while self.stack and self.stack.pop()[0] != tag:
            pass

    def handle_data(self, data):
        if any(on for _, on in self.stack):
            self.text.update(data)


def heavy_text():
    # 脚本里写到按钮上的字、套餐名和日期，页面源码里看不到。
    parser = Heavy()
    parser.text.update(ASCII + PUNCT + '正在登录购买退出没有完成请再试一次未开通已到期免费试用体验周月季年卡套餐天台小时标准高级流量包')
    for page in glob.glob(os.path.join(SITE, 'dist/**/*.html'), recursive=True):
        with open(page, encoding='utf-8') as f:
            parser.feed(f.read())
    return ''.join(sorted(c for c in parser.text if c.isprintable()))


def cut(source, target, text):
    subset.main([
        source, '--text=' + text, '--flavor=woff2', '--output-file=' + target,
        '--layout-features=kern,liga,palt,tnum', '--no-hinting', '--desubroutinize',
        '--name-IDs=0,1,2,4,6,13,14,16,17',
    ])
    print(f'{os.path.relpath(target, REPO)}  {os.path.getsize(target) / 1024:.0f} KB')


def main():
    os.makedirs(OUT, exist_ok=True)
    text, heavy = site_text(), heavy_text()
    for weight, name, chars in ((500, 'Medium', text), (700, 'Bold', text), (800, 'ExtraBold', heavy)):
        cut(os.path.join(FONTS, f'GlowSansSC-{name}.otf'), os.path.join(OUT, f'yh-{weight}.woff2'), chars)
    for weight, name in ((600, 'SemiBold'), (700, 'Bold')):
        cut(os.path.join(FONTS, f'YHNumerals-{name}.ttf'), os.path.join(OUT, f'yh-num-{weight}.woff2'), ASCII + '·—…')
    for name in ('GlowSans-OFL.txt', 'YHNumerals-OFL.txt'):
        shutil.copyfile(os.path.join(FONTS, name), os.path.join(OUT, name))
    with open(os.path.join(OUT, 'chars.json'), 'w', encoding='utf-8') as f:
        json.dump({'all': text, 'heavy': heavy}, f, ensure_ascii=False)
        f.write('\n')
    print(f'{len(text)} 个字，标题和按钮 {len(heavy)} 个')


if __name__ == '__main__':
    main()
