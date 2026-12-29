#!/usr/bin/env python3
"""Builds the alternate app icons (dark, gradient, mono, classic) for both flavors
from each flavor's existing icon. Needs Pillow: /tmp/iconvenv/bin/python tool/generate_app_icons.py

iOS:     ios/Runner/Assets.xcassets/AppIcon-<id>-<flavor>.appiconset (1024 px)
Android: src/<flavor>/res: mipmap-*/ic_launcher_<id>.png (legacy),
         drawable-*/ic_launcher_<id>_{foreground,background}.png and
         mipmap-anydpi-v26/ic_launcher_<id>.xml (adaptive, reusing the flavor's
         ic_launcher_monochrome for themed icons).
"""
import json, os
from PIL import Image, ImageOps, ImageChops

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FLAVORS = ['messenger', 'business']
VARIANTS = ['dark', 'gradient', 'mono', 'classic']


def ramp(stops):
    """256-entry lookup of (r,g,b) from luminance, interpolating the stops."""
    lut = []
    for i in range(256):
        t = i / 255
        for (a, ca), (b, cb) in zip(stops, stops[1:]):
            if a <= t <= b:
                u = (t - a) / (b - a) if b > a else 0
                lut.append(tuple(round(ca[k] + (cb[k] - ca[k]) * u) for k in range(3)))
                break
    return lut


def recolour(rgb, lut):
    g = ImageOps.grayscale(rgb)
    px = g.load()
    out = Image.new('RGB', g.size)
    po = out.load()
    for y in range(g.height):
        for x in range(g.width):
            po[x, y] = lut[px[x, y]]
    return out


GRADIENT = ramp([(0, (18, 4, 40)), (0.45, (150, 40, 190)), (0.75, (255, 90, 120)), (1, (255, 225, 170))])
MONO = ramp([(0, (0, 0, 0)), (1, (255, 255, 255))])
CLASSIC = ramp([(0, (255, 255, 255)), (0.5, (120, 170, 235)), (1, (10, 36, 99))])  # dark -> white, glow -> navy


def transform(variant, im):
    rgb = im.convert('RGB')
    if variant == 'dark':
        # Deeper blacks and a little less glow.
        return rgb.point(lambda v: max(0, int((v - 6) * 0.92)))
    if variant == 'gradient':
        return recolour(rgb, GRADIENT)
    if variant == 'mono':
        return recolour(rgb, MONO)
    if variant == 'classic':
        return recolour(rgb, CLASSIC)
    raise ValueError(variant)


def apply(variant, im):
    out = transform(variant, im)
    if im.mode == 'RGBA':
        out.putalpha(im.getchannel('A'))
    return out


def ios(flavor):
    src = Image.open(f'{ROOT}/ios/Runner/Assets.xcassets/AppIcon-{flavor}.appiconset/Icon-App-1024x1024@1x.png').convert('RGB')
    for v in VARIANTS:
        d = f'{ROOT}/ios/Runner/Assets.xcassets/AppIcon-{v}-{flavor}.appiconset'
        os.makedirs(d, exist_ok=True)
        apply(v, src).save(f'{d}/icon.png')
        json.dump({'images': [{'filename': 'icon.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}],
                   'info': {'author': 'xcode', 'version': 1}}, open(f'{d}/Contents.json', 'w'), indent=2)


DENS = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0}


def android(flavor):
    res = f'{ROOT}/android/app/src/{flavor}/res'
    for dens, k in DENS.items():
        legacy = Image.open(f'{res}/mipmap-{dens}/ic_launcher.png')
        fg = Image.open(f'{res}/drawable-{dens}/ic_launcher_foreground.png')
        bg = Image.open(f'{res}/drawable-{dens}/ic_launcher_background.png')
        for v in VARIANTS:
            apply(v, legacy).save(f'{res}/mipmap-{dens}/ic_launcher_{v}.png')
            apply(v, fg).save(f'{res}/drawable-{dens}/ic_launcher_{v}_foreground.png')
            apply(v, bg).convert('RGB').save(f'{res}/drawable-{dens}/ic_launcher_{v}_background.png')
    for v in VARIANTS:
        with open(f'{res}/mipmap-anydpi-v26/ic_launcher_{v}.xml', 'w') as f:
            f.write(f'''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
<background android:drawable="@drawable/ic_launcher_{v}_background" />
<foreground android:drawable="@drawable/ic_launcher_{v}_foreground" />
<monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
''')


if __name__ == '__main__':
    for fl in FLAVORS:
        ios(fl)
        android(fl)
        print('done', fl)
