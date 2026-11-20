#!/usr/bin/env python3
"""从品牌标（青柠圆角方块 + 三道墨色波浪，和 yhcc.io、官网、App 里画的同一个图形）
重新生成各端图标：安卓启动图标和开屏标、Windows 程序图标和安装向导图片、
官网（deploy/site-patch 和 apps/website）的 favicon 与主屏图标、后台的 favicon。

依赖：rsvg-convert（librsvg）和 Pillow。在 apps/mobile 目录下运行：
    python3 tool/brand_icons.py                 # 全部
    python3 tool/brand_icons.py web admin       # 只生成官网和后台
只覆盖下面列出的图片文件，不改代码和配置。
"""
import io
import math
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont

LIME = '#bbef68'
INK = '#14201c'
CREAM = '#f5f0e6'
LIME_DEEP = '#8dbf3f'
# 64×64 坐标系里的三道波浪，和 lib/core/widgets/brand.dart 的 paintBrandWaves 一致。
WAVES = 'M13 22q9-8 19 0t19 0M13 32q9-8 19 0t19 0M13 42q9-8 19 0t19 0'
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = os.path.dirname(os.path.dirname(ROOT))


def svg(body, view=64):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {view} {view}">{body}</svg>').encode()


def waves(stroke=4.0, color=INK, transform=''):
    t = f' transform="{transform}"' if transform else ''
    return (f'<g{t} fill="none" stroke="{color}" stroke-width="{stroke}" stroke-linecap="round" '
            f'stroke-linejoin="round"><path d="{WAVES}"/></g>')


def tile(stroke=4.0):
    return svg(f'<rect width="64" height="64" rx="16" fill="{LIME}"/>' + waves(stroke))


def round_tile():
    return svg(f'<circle cx="32" cy="32" r="32" fill="{LIME}"/>' + waves())


def foreground():
    # 自适应图标画布 108dp，可见区是中间 72dp（各边留 18dp 给系统做遮罩和动效）。
    # 把 64 单位的方块对到这 72dp 上：波浪宽约 43dp，在 66dp 的安全圆以内。
    return svg(waves(transform='translate(18 18) scale(1.125)'), view=108)


def render(data, size):
    png = subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size), '-f', 'png'],
                         input=data, check=True, capture_output=True).stdout
    return Image.open(io.BytesIO(png)).convert('RGBA')


def save_png(img, rel):
    path = os.path.join(ROOT, rel)
    img.save(path, optimize=True)
    print('wrote', rel, img.size)


def small_stroke(size):
    # 16–32 像素时线条只有一两个像素，稍微加粗才认得出三道波浪。
    return 5.5 if size <= 16 else 5.0 if size <= 24 else 4.6 if size <= 32 else 4.0


def android():
    res = 'android/app/src/main/res'
    for dpi, legacy, fg in [('mdpi', 48, 108), ('hdpi', 72, 162), ('xhdpi', 96, 216),
                            ('xxhdpi', 144, 324), ('xxxhdpi', 192, 432)]:
        save_png(render(tile(small_stroke(legacy)), legacy), f'{res}/mipmap-{dpi}/ic_launcher.png')
        save_png(render(round_tile(), legacy), f'{res}/mipmap-{dpi}/ic_launcher_round.png')
        save_png(render(foreground(), fg), f'{res}/mipmap-{dpi}/ic_launcher_foreground.png')
        save_png(Image.new('RGBA', (fg, fg), LIME), f'{res}/mipmap-{dpi}/ic_launcher_background.png')
    save_png(render(tile(), 288), f'{res}/drawable-nodpi/launch_mark.png')


def windows():
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = [render(tile(small_stroke(s)), s) for s in sizes]
    path = os.path.join(ROOT, 'windows/runner/resources/app_icon.ico')
    frames[-1].save(path, format='ICO', sizes=[(s, s) for s in sizes], append_images=frames[:-1])
    print('wrote windows/runner/resources/app_icon.ico', sizes)
    preview = Image.new('RGBA', (1100, 520), INK)
    x = 40
    draw = ImageDraw.Draw(preview)
    for s, frame in zip(sizes, frames):
        preview.alpha_composite(frame, (x, 260 - s // 2))
        draw.text((x, 260 + 140), f'{s}px', fill='#c9d3cc')
        x += max(s, 40) + 36
    save_png(preview, 'windows/packaging/icon-preview.png')
    wizard()


def favicon_ico(rel):
    sizes = [16, 32, 48]
    frames = [render(tile(small_stroke(s)), s) for s in sizes]
    frames[-1].save(os.path.join(REPO, rel), format='ICO', sizes=[(s, s) for s in sizes],
                    append_images=frames[:-1])
    print('wrote', rel, sizes)


def touch_tile():
    # iOS 会自己给主屏图标切圆角，透明的角会被填成黑色，所以 apple-touch-icon 用满版不透明方块。
    return svg(f'<rect width="64" height="64" fill="{LIME}"/>' + waves())


def web():
    for site in ('deploy/site-patch', 'apps/website/public'):
        favicon_ico(f'{site}/favicon.ico')
        rel = f'{site}/apple-touch-icon.png'
        render(touch_tile(), 180).convert('RGB').save(os.path.join(REPO, rel), optimize=True)
        print('wrote', rel, (180, 180))
    rel = 'deploy/site-patch/favicon-32x32.png'
    render(tile(small_stroke(32)), 32).save(os.path.join(REPO, rel), optimize=True)
    print('wrote', rel, (32, 32))
    # favicon.svg 用 apps/website 里那份（和 yhcc.io/favicon.svg 一字不差），原样复制。
    shutil.copyfile(os.path.join(REPO, 'apps/website/public/favicon.svg'),
                    os.path.join(REPO, 'deploy/site-patch/favicon.svg'))
    print('wrote deploy/site-patch/favicon.svg')


def admin():
    favicon_ico('apps/admin-web/public/favicon.ico')


def font(size):
    for candidate in [os.path.join(ROOT, 'assets/fonts/SmileySans-Oblique.otf'),
                      os.path.join(ROOT, 'assets/fonts/NotoSansSC-Bold.otf')]:
        if os.path.exists(candidate):
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def wizard():
    """Inno Setup 向导左侧大图（164×314 及 2 倍）和右上角小图（55×55 及 2 倍），24 位 BMP。"""
    for scale in (1, 2):
        w, h = 164 * scale, 314 * scale
        img = Image.new('RGBA', (w, h), CREAM)
        layer = Image.new('RGBA', (w, h), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        # 底部三条潮汐线（和 App 里 TideBackdrop 一样的青柠暗面色）。
        for i, y in enumerate((0.80, 0.86, 0.92)):
            pts = []
            for px in range(-10 * scale, w + 10 * scale, 2):
                pts.append((px, y * h + math.sin((px / w) * 2 * math.pi + i * 0.9) * 6 * scale))
            d.line(pts, fill=LIME_DEEP + 'aa', width=max(1, scale + 1))
        img.alpha_composite(layer)
        mark = render(tile(), 72 * scale)
        img.alpha_composite(mark, ((w - mark.width) // 2, 70 * scale))
        draw = ImageDraw.Draw(img)
        title = '宇海VPN'
        f = font(30 * scale)
        tw = draw.textlength(title, font=f)
        draw.text(((w - tw) / 2, 160 * scale), title, font=f, fill=INK)
        sub = font(11 * scale) if scale == 1 else font(22)
        line = '您的安全 宇海守护'
        sw = draw.textlength(line, font=sub)
        draw.text(((w - sw) / 2, 204 * scale), line, font=sub, fill='#3f6b10')
        rel = f'windows/packaging/wizard-image{"" if scale == 1 else "@2x"}.bmp'
        img.convert('RGB').save(os.path.join(ROOT, rel), format='BMP')
        print('wrote', rel, img.size)
        small = Image.new('RGBA', (55 * scale, 55 * scale), '#ffffff')
        small_mark = render(tile(small_stroke(55 * scale)), 47 * scale)
        small.alpha_composite(small_mark, (4 * scale, 4 * scale))
        rel = f'windows/packaging/wizard-small{"" if scale == 1 else "@2x"}.bmp'
        small.convert('RGB').save(os.path.join(ROOT, rel), format='BMP')
        print('wrote', rel, small.size)


if __name__ == '__main__':
    which = sys.argv[1:] or ['android', 'windows', 'web', 'admin']
    if 'android' in which:
        android()
    if 'windows' in which:
        windows()
    if 'web' in which:
        web()
    if 'admin' in which:
        admin()
