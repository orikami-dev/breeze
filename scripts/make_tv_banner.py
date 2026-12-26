#!/usr/bin/env python3
"""Breeze 3.1.1: the Android TV launcher banner, a card.

Orikami (2026-12-19) did not like the 3.0 banner, a small icon tile and the
name on a dark night: « ça devrait être fait en une carte ». The banner is
now one full-bleed card, like the other apps on a TV home screen: the
aurora gradient of the app icon (#FF7A3D, #FF2E7E, #7A3CFF) across the
whole card, a soft light at the top left, the « b » headphone of the icon
in white with the word « Breeze » beside it. No transparent corners (the
launcher rounds the card itself).

Size: 320 x 180 dp, so 640 x 360 px in drawable-xhdpi (the 3.0 file was
320 x 180 px in xhdpi, half the size the launcher shows: it was blurred).

Breeze 3.3: one card per theme, in the colours of its icon (Orikami,
2026-12-26: « faire changer l'icone de l'app selon le thème comme pour la
version smartphone »). The colours too light for white words are deepened.

Writes, from the repository root:
  android/app/src/main/res/drawable-xhdpi/breeze_tv_banner.webp and
      breeze_tv_banner_<theme>.webp   Breeze's own card, and the others
  assets/icons/tv/<theme>.webp   the same cards, for « À propos et aide »
      on a TV
  android/app/src/main/res/drawable-xhdpi/breeze_tv_launch_logo.webp
      the b and the name in white, no background: the TV's opening screen
      (Breeze 3.3, drawable/breeze_tv_launch.xml) when it is not opened from
      its card
  the same folder, breeze_tv_launch_logo_<theme>.webp
      the b in the colours of the theme (Orikami, 2026-12-26: « accorder le
      logo Breeze au démarrage avec le thème »), with
      drawable/breeze_tv_launch_<theme>.xml around it

Usage: python3 scripts/make_tv_banner.py   (Pillow and NumPy; Inter Display
Bold from the system fonts or --font PATH)
       python3 scripts/make_tv_banner.py --preview DIR   also writes the
       banner as PNG in DIR, alone and as a TV launcher row shows it, and
       the cards of all the themes together
"""
import argparse
import colorsys
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_ondea_icon import B_BOX, B_SCALE, B_W, THEMES, b_mask, find_font, rgb  # noqa: E402

W, H = 640, 360  # 320 x 180 dp at xhdpi
SS = 2  # supersampling
RES = 'android/app/src/main/res/drawable-xhdpi'
OUT_ABOUT = 'assets/icons/tv'
OUT_LAUNCH = f'{RES}/breeze_tv_launch_logo'
OUT_LAUNCH_XML = 'android/app/src/main/res/drawable/breeze_tv_launch'
VALUES = 'android/app/src/main/res/values/breeze_tv_launch.xml'  # the backgrounds
LAUNCH_XML = '''<?xml version="1.0" encoding="utf-8"?>
<!-- Breeze 3.3: the TV's opening screen in the theme's colours. Written by
     scripts/make_tv_banner.py; used by values/breeze_tv_launch.xml. -->
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@color/breeze_tv_launch_{theme}" />
    <item>
        <bitmap
            android:gravity="center"
            android:src="@drawable/breeze_tv_launch_logo_{theme}" />
    </item>
</layer-list>
'''
DIM = 0.86  # the aurora on the card, a little deeper than the icon's
CONTRAST = 3.4  # white words on any colour of a card (Breeze's own: 3.45)


def res_name(theme):
    """The drawable of the theme's card (« ongaku » is Breeze's own)."""
    return 'breeze_tv_banner' if theme == 'ongaku' else f'breeze_tv_banner_{theme}'


def contrast(c):
    """White words on the colour (0 to 1 sRGB), WCAG."""
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return 1.05 / (float(lin @ np.array([0.2126, 0.7152, 0.0722])) + 0.05)


def deepen(c):
    """The colour, darker until white reads on it once dimmed. A yellow goes
    to amber on the way: a dark yellow is olive."""
    hue, light, sat = colorsys.rgb_to_hls(*c)
    while contrast(np.clip(c * DIM, 0, 1)) < CONTRAST:
        light -= 0.005
        if 0.085 < hue < 0.16:
            hue = max(0.085, hue - 0.0015)
        c = np.array(colorsys.hls_to_rgb(hue, light, sat), np.float32)
    return c


def gradient(w, h, theme='ongaku', deep=True):
    """The aurora across the card (top left to bottom right), a little
    deeper than the icon's so white stays readable on every part of it,
    with a soft light at the top left and a shade at the bottom."""
    stops = [np.array(rgb(c), np.float32) / 255 for c in THEMES[theme][0]]
    if deep:
        stops = [deepen(c) for c in stops]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    t = np.clip(0.72 * xx / w + 0.28 * yy / h, 0, 1)
    seg = np.minimum((t * (len(stops) - 1)).astype(int), len(stops) - 2)
    f = (t * (len(stops) - 1) - seg)[..., None]
    out = np.zeros((h, w, 3), np.float32)
    for i in range(len(stops) - 1):
        m = (seg == i)[..., None]
        out = np.where(m, stops[i] + (stops[i + 1] - stops[i]) * f, out)
    out *= DIM
    # Light at the top left, shade at the bottom right.
    d = np.sqrt(((xx - 0.18 * w) / w) ** 2 + ((yy - 0.1 * h) / h) ** 2)
    out += (0.14 * np.clip(1 - d / 0.75, 0, 1) ** 2)[..., None]
    out *= (1 - 0.18 * np.clip((yy / h) * 0.6 + (xx / w) * 0.4, 0, 1) ** 2)[..., None]
    return np.clip(out, 0, 1)


def b_white(height):
    """The b in white, its glyph height `height` px (RGBA image)."""
    span = B_BOX[3] - B_BOX[1]
    canvas = int(height / span * 1.3)
    scale = height / span / B_SCALE / canvas
    m = b_mask(canvas, scale)
    box = m.getbbox()
    m = m.crop(box)
    img = Image.new('RGBA', m.size, (255, 255, 255, 0))
    img.putalpha(m)
    return img


def banner(font_path, theme='ongaku'):
    w, h = W * SS, H * SS
    card = Image.fromarray((gradient(w, h, theme) * 255 + 0.5).astype(np.uint8), 'RGB').convert('RGBA')

    font = ImageFont.truetype(font_path, round(92 * SS))
    text = 'Breeze'
    left, _, right, _ = font.getbbox(text)
    tw = right - left
    cap_top = font.getbbox('B')[1]
    base = font.getbbox('B')[3]
    cap = base - cap_top

    glyph = b_white(round(cap * 1.42))
    gap = round(30 * SS)
    total = glyph.width + gap + tw
    x0 = (w - total) // 2
    gy = (h - glyph.height) // 2
    # The text's cap height centred on the card, the b centred with it.
    ty = h // 2 - (cap_top + base) // 2

    # A soft shadow under the b and the name: readable on the light parts.
    shadow = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    shadow.paste((40, 0, 30, 90), (x0, gy + 6 * SS), glyph.split()[3])
    ImageDraw.Draw(shadow).text((x0 + glyph.width + gap - left, ty + 6 * SS), text,
                                font=font, fill=(40, 0, 30, 90))
    card.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(10 * SS)))

    card.alpha_composite(glyph, (x0, gy))
    ImageDraw.Draw(card).text((x0 + glyph.width + gap - left, ty), text, font=font,
                              fill=(255, 255, 255, 255))
    return card.convert('RGB').resize((W, H), Image.LANCZOS)


def launch_logo(font_path, theme=None):
    """The b in the colours of the theme's icon (in white without a theme)
    with the name beside it, on nothing (about 290 dp wide, a third of the
    TV's screen)."""
    font = ImageFont.truetype(font_path, round(138 * SS))
    left, _, right, _ = font.getbbox('Breeze')
    cap_top, base = font.getbbox('B')[1], font.getbbox('B')[3]
    glyph = b_white(round((base - cap_top) * 1.42))
    aurora = glyph
    if theme:
        # On a dark background: the icon's own colours, not deepened.
        colours = gradient(glyph.width, glyph.height, theme, deep=False) / DIM
        aurora = Image.fromarray((colours * 255).clip(0, 255).astype(np.uint8), 'RGB')
        aurora.putalpha(glyph.split()[3])
    gap = round(44 * SS)
    out = Image.new('RGBA', (glyph.width + gap + right - left, glyph.height), (255, 255, 255, 0))
    out.paste(aurora, (0, 0))
    ty = glyph.height // 2 - (cap_top + base) // 2
    name = Image.new('L', out.size, 0)
    ImageDraw.Draw(name).text((glyph.width + gap - left, ty), 'Breeze', font=font, fill=255)
    out.paste((255, 255, 255, 255), (0, 0), name)
    return out.resize((out.width // SS, out.height // SS), Image.LANCZOS)


def preview(img, out_dir):
    """The banner alone, and in a TV launcher row (rounded, at 1080p, next
    to two plain cards, focused: a little larger, with a white edge)."""
    os.makedirs(out_dir, exist_ok=True)
    img.save(os.path.join(out_dir, 'tv-banner.png'))
    row = Image.new('RGB', (1920, 540), (18, 20, 26))
    d = ImageDraw.Draw(row)
    font = ImageFont.truetype(find_font(None), 34)
    d.text((96, 60), 'Applications', font=font, fill=(230, 230, 236))
    x = 96
    for i in range(4):
        focused = i == 1
        cw, ch = (440, 248) if focused else (400, 225)
        y = 150 + (225 - ch) // 2
        if i == 1:
            card = img.resize((cw, ch), Image.LANCZOS)
        else:
            card = Image.new('RGB', (cw, ch), [(60, 64, 76), (44, 70, 90), (70, 54, 60), (50, 60, 50)][i])
        mask = Image.new('L', (cw, ch), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, cw - 1, ch - 1), 16, fill=255)
        if focused:
            d.rounded_rectangle((x - 5, y - 5, x + cw + 4, y + ch + 4), 20, fill=(255, 255, 255))
        row.paste(card, (x, y), mask)
        x += cw + 36
    row.save(os.path.join(out_dir, 'tv-banner-launcher.png'))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--font', help='Inter Display Bold')
    ap.add_argument('--preview', metavar='DIR', help='also write PNG previews in DIR')
    args = ap.parse_args()
    os.makedirs(OUT_ABOUT, exist_ok=True)
    cards = {theme: banner(find_font(args.font), theme) for theme in THEMES}
    for theme, card in cards.items():
        for path in (f'{RES}/{res_name(theme)}.webp', f'{OUT_ABOUT}/{theme}.webp'):
            card.save(path, 'WEBP', lossless=False, quality=90, method=6)
            print(f'TV banner written: {path} ({os.path.getsize(path)} bytes, {W} x {H})')
    # The opening screen: the TV's window before Flutter's first picture.
    logos = {theme: launch_logo(find_font(args.font), theme) for theme in [None, *THEMES]}
    for theme, logo in logos.items():
        path = f'{OUT_LAUNCH}_{theme}.webp' if theme else f'{OUT_LAUNCH}.webp'
        logo.save(path, 'WEBP', lossless=False, quality=92, method=6)
        print(f'TV opening logo written: {path} ({os.path.getsize(path)} bytes, {logo.width} x {logo.height})')
        if theme:
            with open(f'{OUT_LAUNCH_XML}_{theme}.xml', 'w', encoding='utf-8') as f:
                f.write(LAUNCH_XML.format(theme=theme))
    if args.preview:
        preview(cards['ongaku'], args.preview)
        board = Image.new('RGB', (4 * 660 + 20, 2 * 380 + 20), (18, 20, 26))
        for i, card in enumerate(cards.values()):
            board.paste(card, (20 + i % 4 * 660, 20 + i // 4 * 380))
        board.save(os.path.join(args.preview, 'tv-banners.png'))
        grounds = dict(re.findall(r'breeze_tv_launch_(\w+)">#FF(\w{6})<', open(VALUES, encoding='utf-8').read()))
        opening = Image.new('RGB', (4 * 660 + 20, 2 * 380 + 20), (60, 62, 70))
        for i, theme in enumerate(THEMES):
            screen = Image.new('RGB', (1920, 1080), rgb(grounds[theme]))
            logo = logos[theme]
            screen.paste(logo, ((1920 - logo.width) // 2, (1080 - logo.height) // 2), logo)
            opening.paste(screen.resize((640, 360), Image.LANCZOS), (20 + i % 4 * 660, 20 + i // 4 * 380))
        opening.save(os.path.join(args.preview, 'tv-openings.png'))


if __name__ == '__main__':
    main()
