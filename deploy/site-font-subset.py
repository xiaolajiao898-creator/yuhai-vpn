#!/usr/bin/env python3
"""重新裁剪官网标题字体 deploy/site-patch/assets/fonts/yh-display.woff2。

官网的 h1、h2 和顶栏「宇海VPN」用得意黑（Smiley Sans，SIL OFL 1.1）。整套字体约 2 MB，
这里只留下六个页面标题里实际用到的字，外加数字、英文字母和常用标点，输出 WOFF2（约 20 KB）。
改了页面标题之后在仓库根目录运行一次：
    python3 deploy/site-font-subset.py
依赖：fontTools 和 brotli（pip install fonttools brotli）。

字体许可规定改过的版本不能沿用保留名（Smiley、得意黑），所以子集改名为 YhDisplay；
版权、作者、许可说明原样保留，许可全文放在同目录的 yh-display-OFL.txt。
页面标题里有子集缺的字时，浏览器会用备用字体显示那几个字，所以改标题后记得重新运行。
"""
import glob
import html
import os
import re

from fontTools import subset
from fontTools.ttLib import TTFont

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(REPO, 'deploy/site-patch')
SOURCE = os.path.join(REPO, 'apps/mobile/assets/fonts/SmileySans-Oblique.otf')
LICENSE = os.path.join(REPO, 'apps/mobile/assets/fonts/SmileySans-OFL.txt')
OUT = os.path.join(SITE, 'assets/fonts/yh-display.woff2')
NAME = 'YhDisplay'
# 数字、英文字母、常用中英文标点：标题里以后加个数字或英文词也不会掉字。
BASE = ''.join(chr(c) for c in range(0x20, 0x7f)) + '，。！？、：；「」『』（）《》·—…“”‘’'


def heading_text():
    text = set(BASE)
    pages = [os.path.join(SITE, 'index.html')] + sorted(glob.glob(os.path.join(SITE, '*/index.html')))
    for page in pages:
        with open(page, encoding='utf-8') as f:
            source = f.read()
        parts = [m.group(2) for m in re.finditer(r'<(h1|h2)\b[^>]*>(.*?)</\1>', source, flags=re.S)]
        parts += re.findall(r'class="brand-name">([^<]*)<', source)
        for part in parts:
            text.update(html.unescape(re.sub(r'<[^>]+>', '', part)))
    return ''.join(sorted(c for c in text if not c.isspace() or c == ' '))


def rename(font):
    names = font['name']
    for record in list(names.names):
        if record.nameID in (1, 4, 6, 16):
            names.setName(NAME, record.nameID, record.platformID, record.platEncID, record.langID)
        elif record.nameID == 3:
            names.setName(f'{NAME}-Subset', record.nameID, record.platformID, record.platEncID, record.langID)
    # 只留英文名记录，去掉含原保留名的中文名（「得意黑」）。
    names.names = [r for r in names.names if r.langID in (0, 1033)]
    if 'CFF ' in font:
        cff = font['CFF '].cff
        cff.fontNames = [NAME]
        top = cff.topDictIndex[0]
        for key in ('FullName', 'FamilyName'):
            if hasattr(top, key):
                setattr(top, key, NAME)


def main():
    chars = heading_text()
    options = subset.Options()
    options.flavor = 'woff2'
    options.layout_features = ['*']
    options.name_IDs = ['*']
    options.name_languages = ['*']
    options.hinting = False
    options.desubroutinize = True
    font = subset.load_font(SOURCE, options)
    sub = subset.Subsetter(options)
    sub.populate(text=chars)
    sub.subset(font)
    rename(font)
    subset.save_font(font, OUT, options)
    with open(LICENSE, encoding='utf-8') as f:
        license_text = f.read()
    with open(os.path.join(SITE, 'assets/fonts/yh-display-OFL.txt'), 'w', encoding='utf-8') as f:
        f.write('# yh-display.woff2 是下面这款字体（得意黑 / Smiley Sans）按本站标题用字裁剪的子集。\n'
                '# 依照 OFL，裁剪后的版本不再使用保留名，改名为 YhDisplay。\n\n' + license_text)

    check = TTFont(OUT)
    assert check.flavor == 'woff2', check.flavor
    missing = [c for c in chars if ord(c) not in check.getBestCmap()]
    with open(OUT, 'rb') as f:
        assert f.read(4) == b'wOF2'
    print(f'wrote {os.path.relpath(OUT, REPO)}: {len(chars)} 个字符, {os.path.getsize(OUT)} 字节')
    if missing:
        print('源字体里没有这些字（浏览器会用备用字体）：', ''.join(missing))


if __name__ == '__main__':
    main()
