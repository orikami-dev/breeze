#!/usr/bin/env python3
"""Ondéa icon, "La vague": a luminous wave in the aurora gradient
(#FF7A3D, #FF2E7E, #7A3CFF) with a soft halo, on a night tile (#1A1C2E to
#07080D, top to bottom). Same drawing as the 1024 SVG reference:

    M 150 560 C 260 560 290 330 400 330 C 520 330 500 700 624 700
              C 740 700 760 470 874 470
    halo: stroke 120, blur 46, opacity 0.85; wave: stroke 96;
    highlight: white stroke 18, opacity 0.55; tile: rounded square r 232.

Each theme of the app gets the same wave in its own colours, on a night
tinted by it (one launcher alias per theme, see AndroidManifest.xml).

Ondéa Glass, the default theme (alias "ongaku"), the app's main icon: the
wave in frosted glass, a translucent tube that refracts the aurora glowing
behind it on the night, with a bright rim, a specular streak along its top,
warm light gathered at its lower edge and a soft shadow. Its adaptive icon
has the aurora night as a bitmap background (ic_launcher_adaptive_back) and
the glass wave, refraction baked in, as its foreground. Its variants are
drawn the same way in their own colours (ic_launcher_<variant>_back),
since Orikami asked for every theme icon in glass (2026-12-08).

Writes, from the repository root:
  android/app/src/main/res/mipmap-*/       legacy and round icons, adaptive
                                           foregrounds, monochrome layer
  android/app/src/main/res/mipmap-anydpi-v26/  adaptive icons (+ round)
  android/app/src/main/res/drawable/ondea_icon_bg_*.xml  night gradients
                                           (variants; Ondéa Glass: bitmap)
  android/app/src/main/res/drawable-*/ic_launcher_foreground.png
                                           notification icon (white wave)
  assets/icons/palettes/*.png              theme previews (Settings, Home)
  assets/icons/ic_launcher.png             desktop icon (Linux)
  assets/icons/ondea_glyph.png             one-colour wave (recap card)
  assets/icons/ondea_icon.png              1024 tile (sources, store)
  assets/icons/ondea_banner.png            About page banner
  windows/runner/resources/app_icon.{png,ico}
  docs/images/ondea-icon.png               README

Usage: python3 scripts/make_ondea_icon.py   (Pillow and NumPy; Inter Display
Bold for the banner, from the system fonts or --font PATH)
       python3 scripts/make_ondea_icon.py --preview DIR   only a board of the
       icons (Ondéa Glass next to its variants) in DIR, nothing else written
"""
import argparse
import math
import os
import sys

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

S = 1024  # reference canvas
SS = 2  # supersampling of the drawing
PATH = [
    ((150, 560), (260, 560), (290, 330), (400, 330)),
    ((400, 330), (520, 330), (500, 700), (624, 700)),
    ((624, 700), (740, 700), (760, 470), (874, 470)),
]
WAVE_X0, WAVE_X1 = 150, 874  # bounding box of the curve (gradient span)

# name: (wave gradient left to right, night top, night bottom)
THEMES = {
    # Ondéa Glass, the default theme (alias "ongaku", kept from Ongaku 1.3),
    # drawn in glass (GLASS below).
    'ongaku': (['#FF7A3D', '#FF2E7E', '#7A3CFF'], '#1A1C2E', '#07080D'),
    'washi': (['#FFB35C', '#FF5A40', '#D0243F'], '#2A1B1C', '#0D0909'),
    'sumi': (['#DCCFFF', '#A993F5', '#6A4BC4'], '#1C1B22', '#0A0A0C'),
    'ai': (['#8FE3FF', '#7A9DE8', '#4A63D8'], '#141B2E', '#06080F'),
    'matcha': (['#E3F28C', '#8DC26A', '#3E9A5E'], '#152119', '#060A07'),
    'sakura': (['#FFD3E0', '#F28DAB', '#C8486F'], '#271920', '#0C0709'),
    'kin': (['#FFF1B0', '#E8B931', '#C07A12'], '#241E12', '#0B0905'),
}
GLASS = set(THEMES)  # themes whose wave is made of glass (all, since 2026-12-08)
GLASS_STROKE = 104  # the glass tube, a little thicker than the wave
DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}


def rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def bezier(p0, p1, p2, p3, n=900):
    pts = []
    for i in range(n + 1):
        t = i / n
        u = 1 - t
        pts.append((
            u ** 3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t ** 3 * p3[0],
            u ** 3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t ** 3 * p3[1],
        ))
    return pts


CURVE = []
for seg in PATH:
    CURVE += bezier(*seg)[(1 if CURVE else 0):]


def stroke_mask(size, width, scale=1.0, offset=(0, 0)):
    """The wave stroked with round caps, as an L mask of size x size.

    The reference curve (1024 units) is scaled by scale * size / S and moved
    by offset (in output pixels) from the centred position."""
    k = scale * size / S
    cx = cy = size / 2
    pts = [(cx + (x - 512) * k + offset[0], cy + (y - 512) * k + offset[1]) for x, y in CURVE]
    r = max(0.5, width * k / 2)
    m = Image.new('L', (size, size), 0)
    d = ImageDraw.Draw(m)
    # A disc stamped along the curve: a solid stroke with round caps (wide
    # polylines leave seams between their segments).
    for x, y in pts:
        d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    return m


def hgradient(size, stops, scale=1.0, offset=0.0):
    """Horizontal gradient over the curve's span (SVG objectBoundingBox)."""
    k = scale * size / S
    x0 = size / 2 + (WAVE_X0 - 512) * k + offset
    x1 = size / 2 + (WAVE_X1 - 512) * k + offset
    cols = [rgb(c) for c in stops]
    row = Image.new('RGB', (size, 1))
    px = row.load()
    for x in range(size):
        t = min(1.0, max(0.0, (x + 0.5 - x0) / (x1 - x0)))
        seg = min(len(cols) - 2, int(t * (len(cols) - 1)))
        f = t * (len(cols) - 1) - seg
        a, b = cols[seg], cols[seg + 1]
        px[x, 0] = tuple(round(a[i] + (b[i] - a[i]) * f) for i in range(3))
    return row.resize((size, size), Image.NEAREST)


def vgradient(size, top, bottom):
    a, b = rgb(top), rgb(bottom)
    col = Image.new('RGB', (1, size))
    px = col.load()
    for y in range(size):
        t = (y + 0.5) / size
        px[0, y] = tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))
    return col.resize((size, size), Image.NEAREST)


def with_alpha(color_img, mask, opacity=1.0):
    out = color_img.convert('RGBA')
    if opacity != 1.0:
        mask = mask.point(lambda v: round(v * opacity))
    out.putalpha(mask)
    return out


def wave_layer(size, stops, scale=1.0, halo=True, highlight=True):
    """The wave alone on a transparent canvas: halo, wave, highlight."""
    big = size * SS
    layer = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    grad = hgradient(big, stops, scale)
    k = scale * big / S
    if halo:
        glow = stroke_mask(big, 120, scale).filter(ImageFilter.GaussianBlur(46 * k))
        layer.alpha_composite(with_alpha(grad, glow, 0.85))
    layer.alpha_composite(with_alpha(grad, stroke_mask(big, 96, scale)))
    if highlight:
        white = Image.new('RGB', (big, big), (255, 255, 255))
        layer.alpha_composite(with_alpha(white, stroke_mask(big, 18, scale), 0.55))
    return layer.resize((size, size), Image.LANCZOS)


# ---------------------------------------------------------------- glass

def _arr(img):
    return np.asarray(img, dtype=np.float32) / 255.0


def _img(a):
    return Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8))


def _blur(a, r):
    if a.ndim == 3:
        return np.stack([_blur(a[..., i], r) for i in range(a.shape[2])], -1)
    return _arr(_img(a).filter(ImageFilter.GaussianBlur(r)))


def _shift(a, dx, dy):
    """a moved by (dx, dy) pixels, empty where nothing comes in."""
    out = np.zeros_like(a)
    h, w = a.shape[:2]
    out[max(0, dy):h + min(0, dy), max(0, dx):w + min(0, dx)] = \
        a[max(0, -dy):h + min(0, -dy), max(0, -dx):w + min(0, -dx)]
    return out


# Day versions (the "_auto" icons, which follow the phone's light or dark
# mode when the app's theme mode is Système): a white frosted tile.
DAY = False


def day_colours(theme):
    """Top and bottom of the day tile: white, faintly tinted by the theme."""
    mid = rgb(THEMES[theme][0][1])
    top = tuple(round(255 * 0.97 + c * 0.03) for c in mid)
    bottom = tuple(round(232 * 0.9 + c * 0.1) for c in mid)
    return '#%02X%02X%02X' % top, '#%02X%02X%02X' % bottom


def glass_backdrop(size, theme, scale=1.0):
    """The night with the aurora glowing behind the glass wave, a little
    below it (RGB array); by DAY, a white tile with a softer glow."""
    stops, top, bottom = THEMES[theme]
    if DAY:
        top, bottom = day_colours(theme)
    k = scale * size / S
    night = _arr(vgradient(size, top, bottom))
    grad = _arr(hgradient(size, stops, scale))
    glow = 0.6 if DAY else 1.0
    band = _blur(_arr(lines_mask(size, scale, grow=12)), 70 * k) * 0.6 * glow
    core = _blur(_arr(lines_mask(size, scale)), 34 * k) * 0.35 * glow
    a = np.clip(band + core, 0, 1)[..., None]
    return night * (1 - a) + grad * a


def glass_wave(size, theme, backdrop, scale=1.0):
    """The glass wave over backdrop, as an RGBA array (straight alpha):
    shadow, translucent body that refracts the backdrop, highlights."""
    stops = THEMES[theme][0]
    k = scale * size / S
    m = _arr(stroke_mask(size, GLASS_STROKE, scale))

    # The body: what is behind, blurred (frosted), seen through the tube as
    # through a lens (the aurora below rises into it), livelier, lighter.
    body = _blur(backdrop, 16 * k)
    body = np.stack([_shift(body[..., i], 0, -int(70 * k)) for i in range(3)], -1)
    gray = body.mean(-1, keepdims=True)
    body = np.clip(gray + (body - gray) * 1.35, 0, 1) * 0.8 + 0.2
    # Clear in the middle of the tube, denser at its edges (Fresnel).
    edge = np.clip((1 - _blur(m, 22 * k)) * 2.2, 0, 1)
    alpha = m * (0.55 + 0.4 * edge)
    # Volume: light on the upper side, shade on the lower one.
    d = int(26 * k)
    up = _blur(np.clip(m - _shift(m, 0, d), 0, 1), 10 * k) * m
    low = _blur(np.clip(m - _shift(m, 0, -d), 0, 1), 10 * k) * m
    rgb = body * (1 - 0.35 * low[..., None]) + 0.3 * up[..., None]
    # Warm light gathered at the lower inner edge (caustic).
    grad = _arr(hgradient(size, stops, scale))
    caustic = _blur(np.clip(m - _shift(m, 0, -int(12 * k)), 0, 1), 4 * k) * m
    rgb = rgb * (1 - 0.6 * caustic[..., None]) + np.clip(grad * 1.3, 0, 1) * 0.6 * caustic[..., None]
    alpha = np.maximum(alpha, 0.85 * caustic)

    # Highlights: a thin rim, brighter on top, the streak along the top of
    # the tube and a glint on the first crest.
    eroded = _arr(_img(m).filter(ImageFilter.MinFilter(max(3, int(5 * k) | 1))))
    rim = _blur(np.clip(m - eroded, 0, 1), 0.8 * k) * (0.35 + 0.45 * up / max(float(up.max()), 1e-3))
    streak = _blur(_arr(stroke_mask(size, 13, scale, (0, -25 * k))), 2.2 * k) * m
    yy, xx = np.mgrid[0:size, 0:size]
    cx, cy = size / 2 + (370 - 512) * k, size / 2 + (300 - 512) * k
    glint = np.exp(-(((xx - cx) / (26 * k)) ** 2 + ((yy - cy) / (12 * k)) ** 2)) * m
    high = np.clip(np.maximum(np.maximum(rim, streak * 0.92), glint), 0, 1)

    # The shadow of the glass on the night.
    shadow = _blur(_shift(m, 0, int(22 * k)), 24 * k) * (0.28 if DAY else 0.55) * (1 - m)

    # Layers composited (premultiplied): shadow, body, highlights.
    out_a = shadow
    out_c = np.zeros_like(rgb)
    out_c = rgb * alpha[..., None] + out_c * (1 - alpha[..., None])
    out_a = alpha + out_a * (1 - alpha)
    out_c = high[..., None] + out_c * (1 - high[..., None])
    out_a = high + out_a * (1 - high)
    straight = np.where(out_a[..., None] > 1e-4, out_c / np.maximum(out_a[..., None], 1e-4), 0)
    return np.concatenate([straight, out_a[..., None]], -1)


# ---------------------------------------------------------------- lines
# Since 2026-12-08 (Breeze) the icon is "La vague d'origine" (Orikami's pick
# among six pistes): the original wave drawn as three parallel strokes, the
# middle one thicker, in the theme's gradient.
LINE_SCALE = 0.82  # the curve, shrunk around the centre
LINES = [(-84, 30, 0.75), (0, 50, 1.0), (84, 30, 0.75)]  # (dy, width, opacity)


def _line_points(size, scale, dy, offset=(0, 0)):
    k = scale * size / S
    return [(size / 2 + (x - 512) * LINE_SCALE * k + offset[0],
             size / 2 + ((y - 512) * LINE_SCALE + dy) * k + offset[1]) for x, y in CURVE]


def line_mask(size, index, scale=1.0, offset=(0, 0), grow=0.0, width=None):
    """One of the three strokes as an L mask, widened by grow (reference
    units) on each side, or drawn at width."""
    dy, w, _ = LINES[index]
    k = scale * size / S
    r = max(0.5, ((w if width is None else width) / 2 + grow) * k)
    m = Image.new('L', (size, size), 0)
    d = ImageDraw.Draw(m)
    for x, y in _line_points(size, scale, dy, offset):
        d.ellipse((x - r, y - r, x + r, y + r), fill=255)
    return m


def lines_mask(size, scale=1.0, offset=(0, 0), grow=0.0, thicken=1.0, gap=0.0):
    """The three strokes together; thicken scales their widths. With gap
    (flat, one-colour uses: themed icon, notification), the outer strokes
    stop gap units short of the middle one, so the three stay apart."""
    m = Image.new('L', (size, size), 0)
    for i, (_, w, _) in enumerate(LINES):
        if i != 1:
            m = ImageChops.lighter(m, line_mask(size, i, scale, offset, grow, w * thicken))
    if gap:
        cut = line_mask(size, 1, scale, offset, grow + gap, LINES[1][1] * thicken)
        m = ImageChops.subtract(m, cut)
    return ImageChops.lighter(m, line_mask(size, 1, scale, offset, grow, LINES[1][1] * thicken))


LINE_ORDER = (0, 2, 1)  # back to front: the outer strokes behind the middle one
LINE_DEPTH = {0: 0.76, 2: 0.86, 1: 1.0}  # farther strokes are darker


def glass_lines(size, theme, backdrop, scale=1.0):
    """The three strokes over backdrop, as an RGBA array (straight alpha),
    in relief: each is a lit tube (light from the top left, shade under),
    the farther ones darker, and each casts a shadow on what lies behind,
    so the waves stay apart where they cross (Orikami, 2026-12-08)."""
    stops = THEMES[theme][0]
    k = scale * size / S
    grad = _arr(hgradient(size, stops, scale))
    out_c = np.zeros_like(grad)
    out_a = np.zeros(grad.shape[:2], np.float32)

    def over(colour, alpha):
        nonlocal out_c, out_a
        a = alpha[..., None]
        out_c = colour * a + out_c * (1 - a)
        out_a = alpha + out_a * (1 - alpha)

    black = np.zeros_like(grad)
    white = np.ones_like(grad)
    for i in LINE_ORDER:
        _, w, _ = LINES[i]
        m = _blur(_arr(line_mask(size, i, scale)), 0.6 * k)
        # Shadow on whatever is behind: tight contact shade and a softer drop.
        contact = _blur(_arr(line_mask(size, i, scale, (0, 6 * k), grow=5)), 4 * k)
        drop = _blur(_shift(m, int(4 * k), int(18 * k)), 14 * k)
        shade = np.clip(contact * 0.55 + drop * 0.45, 0, 1) * (1 - m) * (0.5 if DAY else 0.8)
        over(black, shade)
        # The tube: a height field across the stroke, lit from the top left.
        h = _blur(m, w * 0.3 * k)
        gy, gx = np.gradient(h)
        mag = np.sqrt(gx * gx + gy * gy)
        lit = -(gy * 0.88 + gx * 0.47) / max(float(mag.max()), 1e-6)
        lit = np.clip(lit, -1, 1)
        depth = LINE_DEPTH[i]
        base = np.clip(grad * depth, 0, 1)
        shaded = base * (0.92 + 0.22 * np.clip(lit, 0, 1) - 0.32 * np.clip(-lit, 0, 1))[..., None]
        over(np.clip(shaded, 0, 1), m)
        # A specular streak on the upper side and a thin light rim.
        spec = np.clip((lit - 0.35) / 0.65, 0, 1) ** 1.4 * m * (0.7 * depth)
        over(white, spec)
    straight = np.where(out_a[..., None] > 1e-4, out_c / np.maximum(out_a[..., None], 1e-4), 0)
    return np.concatenate([np.clip(straight, 0, 1), out_a[..., None]], -1)


# ---------------------------------------------------------------- the b
# Since 2026-12-08 13:52 (Breeze) the icon is "L'arceau large", Orikami's
# pick: a lowercase b that is also one side of a headphone. The stem rises
# into a wide headband, the bowl is the ear cup with its speaker. Flat: the
# theme's gradient across the glyph, on a plain tile (night or day).
B_W = 0.092  # stroke width, in tile units (1 = the reference tile)
B_SX = 0.365  # stem centre
B_C = (0.535, 0.615)  # cup centre
B_R = 0.17  # cup radius (centre line)
B_TOP = 0.42  # where the headband starts to bend
B_BAND = 0.24  # headband radius
B_END = 1.55  # where the headband stops (in pi)
B_DOT = 0.052  # speaker radius
B_CENTRE = (0.535, 0.4825)  # middle of the glyph's bounding box
B_SCALE = 0.86  # the glyph on the tile (it spans 70 % of it at 1)
B_BOX = (B_SX - B_W / 2, B_TOP - B_BAND - B_W / 2, B_C[0] + B_R + B_W / 2, B_C[1] + B_R + B_W / 2)


def _b_path():
    pts = []
    y0, y1 = B_C[1] + B_R, B_TOP
    pts += [(B_SX, y0 + (y1 - y0) * i / 400) for i in range(401)]
    a0, a1 = math.pi, B_END * math.pi
    pts += [(B_SX + B_BAND + B_BAND * math.cos(a0 + (a1 - a0) * i / 600),
             B_TOP + B_BAND * math.sin(a0 + (a1 - a0) * i / 600)) for i in range(601)]
    pts += [(B_C[0] + B_R * math.cos(2 * math.pi * i / 1400),
             B_C[1] + B_R * math.sin(2 * math.pi * i / 1400)) for i in range(1400)]
    return pts


B_PATH = _b_path()


def _b_xy(size, scale, x, y):
    k = B_SCALE * scale * size
    return size / 2 + (x - B_CENTRE[0]) * k, size / 2 + (y - B_CENTRE[1]) * k


def b_mask(size, scale=1.0, thicken=1.0):
    """The b as an L mask, centred, at scale (1: the reference tile)."""
    m = Image.new('L', (size, size), 0)
    d = ImageDraw.Draw(m)
    r = B_W * thicken * B_SCALE * scale * size / 2
    for x, y in B_PATH:
        X, Y = _b_xy(size, scale, x, y)
        d.ellipse((X - r, Y - r, X + r, Y + r), fill=255)
    X, Y = _b_xy(size, scale, *B_C)
    rd = B_DOT * B_SCALE * scale * size
    d.ellipse((X - rd, Y - rd, X + rd, Y + rd), fill=255)
    return m


def b_gradient(size, stops, scale=1.0):
    """The theme's gradient across the glyph (bottom left to top right),
    so every colour of it shows (RGB array)."""
    x0, y0 = _b_xy(size, scale, B_BOX[0], B_BOX[1])
    x1, y1 = _b_xy(size, scale, B_BOX[2], B_BOX[3])
    cols = [np.array(rgb(c), np.float32) / 255 for c in stops]
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    t = np.clip(0.6 * (xx - x0) / (x1 - x0) + 0.4 * (y1 - yy) / (y1 - y0), 0, 1)
    seg = np.minimum((t * (len(cols) - 1)).astype(int), len(cols) - 2)
    f = (t * (len(cols) - 1) - seg)[..., None]
    out = np.zeros((size, size, 3), np.float32)
    for i in range(len(cols) - 1):
        m = (seg == i)[..., None]
        out = np.where(m, cols[i] + (cols[i + 1] - cols[i]) * f, out)
    return out


def b_tile_colour(theme):
    """The plain tile: the theme's night, or its white by DAY."""
    if DAY:
        return rgb(day_colours(theme)[0])
    _, top, bottom = THEMES[theme]
    return tuple((a + b) // 2 for a, b in zip(rgb(top), rgb(bottom)))


def b_backdrop(size, theme, scale=1.0):
    return np.ones((size, size, 3), np.float32) * (np.array(b_tile_colour(theme), np.float32) / 255)


def b_glyph(size, theme, scale=1.0):
    """The b in the theme's gradient, as an RGBA array (straight alpha)."""
    a = _arr(b_mask(size, scale))
    return np.concatenate([b_gradient(size, THEMES[theme][0], scale), a[..., None]], -1)


def glass_tile_art(size, theme, scale=1.0):
    """Square glass art (backdrop and wave), supersampled, as RGB Image."""
    big = size * SS
    back = b_backdrop(big, theme, scale)
    wave = b_glyph(big, theme, scale)
    a = wave[..., 3:]
    img = back * (1 - a) + wave[..., :3] * a
    return _img(img).resize((size, size), Image.LANCZOS)


def glass_foreground(size, theme):
    """Adaptive foreground: the glass wave alone, refraction baked from the
    adaptive background (same scale, so they line up)."""
    big = size * SS
    wave = b_glyph(big, theme, ADAPTIVE_SCALE)
    return Image.fromarray((np.clip(wave, 0, 1) * 255 + 0.5).astype(np.uint8), 'RGBA').resize(
        (size, size), Image.LANCZOS)


def glass_background(size, theme):
    """Adaptive background: the aurora night, full bleed."""
    big = size * SS
    return _img(b_backdrop(big, theme, ADAPTIVE_SCALE)).resize((size, size), Image.LANCZOS)


def shape_mask(size, shape):
    big = size * SS
    m = Image.new('L', (big, big), 0)
    d = ImageDraw.Draw(m)
    if shape == 'circle':
        d.ellipse((0, 0, big - 1, big - 1), fill=255)
    else:
        d.rounded_rectangle((0, 0, big - 1, big - 1), round(big * 232 / S), fill=255)
    return m.resize((size, size), Image.LANCZOS)


def tile(size, theme, shape='square'):
    """Full icon: night tile (rounded square or circle) with the wave."""
    stops, top, bottom = THEMES[theme]
    scale = 0.94 if shape == 'circle' else 1.0
    if theme in GLASS:
        img = glass_tile_art(size, theme, scale).convert('RGBA')
    else:
        img = vgradient(size, top, bottom).convert('RGBA')
        img.alpha_composite(wave_layer(size, stops, scale))
    img.putalpha(shape_mask(size, shape))
    return img


# Adaptive icons: 108 dp canvas, 72 dp shown, 66 dp safe circle. The
# reference tile (1024) maps onto the 72 dp shown, so the wave keeps its
# proportions; its stroke then stays within a 29 dp radius (safe: 33 dp).
ADAPTIVE_SCALE = 72 / 108


def foreground(size, theme):
    stops = THEMES[theme][0]
    return wave_layer(size, stops, ADAPTIVE_SCALE)


def monochrome(size):
    """Android 13 themed icons: only the alpha counts, the wave alone."""
    big = size * SS
    m = b_mask(big, ADAPTIVE_SCALE).resize((size, size), Image.LANCZOS)
    img = Image.new('RGBA', (size, size), (255, 255, 255, 0))
    img.putalpha(m)
    return img


def silhouette(size, height_ratio=0.84, thicken=1.15):
    """The b in white, its height height_ratio of the canvas (notification,
    glyph); a little bolder than the icon's, to stay readable at 24 dp."""
    big = size * SS
    span = (B_BOX[3] - B_BOX[1]) + B_W * (thicken - 1)
    m = b_mask(big, height_ratio / span / B_SCALE, thicken).resize((size, size), Image.LANCZOS)
    img = Image.new('RGBA', (size, size), (255, 255, 255, 0))
    img.putalpha(m)
    return img


def max_radius_dp():
    """How far the adaptive b reaches from the centre, in dp."""
    m = np.asarray(b_mask(S, ADAPTIVE_SCALE)) > 0
    yy, xx = np.nonzero(m)
    far = float(np.sqrt((xx + 0.5 - S / 2) ** 2 + (yy + 0.5 - S / 2) ** 2).max())
    return far * 108 / S


def adaptive_xml(background, foreground_name):
    """background: a drawable or mipmap reference, without the @."""
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<!-- Ondéa: made by scripts/make_ondea_icon.py -->\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        f'  <background android:drawable="@{background}"/>\n'
        f'  <foreground android:drawable="@mipmap/{foreground_name}"/>\n'
        '  <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
        '</adaptive-icon>\n'
    )


def gradient_xml(top, bottom):
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<!-- Ondéa: night of the app icon (scripts/make_ondea_icon.py) -->\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android">\n'
        f'    <gradient android:angle="270" android:startColor="{top}" android:endColor="{bottom}"/>\n'
        '</shape>\n'
    )


def banner(path, font_path, icon):
    """About page banner, 3:1: the icon and "Breeze" on the night."""
    W, H = 1800, 600
    top, bottom = THEMES['ongaku'][1], THEMES['ongaku'][2]
    a, b = rgb(top), rgb(bottom)
    bg = Image.new('RGB', (W, H))
    px = bg.load()
    for y in range(H):
        for x in range(W):
            # Lighter at the top left, deeper at the bottom right.
            t = min(1.0, max(0.0, 0.85 * y / H + 0.35 * x / W - 0.1))
            px[x, y] = tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))
    bg = bg.convert('RGBA')

    font = ImageFont.truetype(font_path, 236)
    text = 'Breeze'
    left, tb, right, bb = font.getbbox(text)
    tw = right - left
    size = 300
    gap = 84
    x0 = (W - (size + gap + tw)) // 2
    iy = (H - size) // 2

    # A faint aurora light behind the icon.
    glow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse(
        (x0 - 120, iy - 120, x0 + size + 120, iy + size + 120), fill=rgb('#FF2E7E') + (60,))
    bg.alpha_composite(glow.filter(ImageFilter.GaussianBlur(110)))

    # The icon, with a soft shadow and a hairline light edge.
    ic = icon.resize((size, size), Image.LANCZOS)
    shadow = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 150), (x0, iy + 16), ic.split()[3])
    bg.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(24)))
    edge = Image.new('RGBA', (size, size), (255, 255, 255, 0))
    ring = ImageChops.subtract(ic.split()[3], ic.split()[3].filter(ImageFilter.MinFilter(5)))
    edge.putalpha(ring.point(lambda v: v * 34 // 255))
    bg.alpha_composite(ic, (x0, iy))
    bg.alpha_composite(edge, (x0, iy))

    # The name, optically centred on the icon (cap height and x-height).
    d = ImageDraw.Draw(bg)
    cap_top = font.getbbox('O')[1]
    base = font.getbbox('n')[3]
    ty = H // 2 - (cap_top + base) // 2
    d.text((x0 + size + gap - left, ty), text, font=font, fill=rgb('#F4F3F8'))
    bg.convert('RGB').save(path, optimize=True)


def find_font(arg):
    for p in [arg,
              '/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf',
              '/usr/share/fonts/truetype/inter/InterDisplay-Bold.ttf']:
        if p and os.path.exists(p):
            return p
    sys.exit('Inter Display Bold not found: pass --font PATH')


def preview(out_dir):
    """A board, at scale 1: Ondéa Glass large, as an adaptive icon (masked
    as a circle and a squircle) and at launcher sizes, then the variants."""
    os.makedirs(out_dir, exist_ok=True)
    pad = 40
    board = Image.new('RGBA', (1300, 1150), (236, 236, 240, 255))
    board.alpha_composite(Image.new('RGBA', (1300, 360), (18, 18, 22, 255)), (0, 790))
    glass = tile(512, 'ongaku')
    board.alpha_composite(glass, (pad, pad))
    # The adaptive layers as a launcher shows them: the middle 72 of 108 dp.
    fore = glass_foreground(432, 'ongaku')
    back = glass_background(432, 'ongaku').convert('RGBA')
    back.alpha_composite(fore)
    shown = back.crop((72, 72, 360, 360)).resize((240, 240), Image.LANCZOS)
    for i, shape in enumerate(['circle', 'square']):
        icon = shown.copy()
        icon.putalpha(shape_mask(240, shape))
        board.alpha_composite(icon, (600 + i * 270, pad))
    x = 600
    for px in (192, 144, 96, 48):
        board.alpha_composite(glass.resize((px, px), Image.LANCZOS), (x, 330))
        x += px + 24
    # Ondéa Glass first, then its variants, on light and on dark.
    for y, px in [(600, 144), (820, 144), (1000, 96)]:
        x = pad
        for theme in THEMES:
            board.alpha_composite(tile(px, theme), (x, y))
            x += px + (40 if theme == 'ongaku' else 16)
    # The "_auto" pair (day, then night) on a light and a dark wallpaper.
    global DAY
    pairs = Image.new('RGBA', (1300, 400), (236, 236, 240, 255))
    pairs.alpha_composite(Image.new('RGBA', (1300, 200), (18, 18, 22, 255)), (0, 200))
    for row, day in enumerate((True, False)):
        DAY = day
        x = pad
        for theme in THEMES:
            pairs.alpha_composite(tile(144, theme), (x, 28 + row * 200))
            x += 144 + (40 if theme == 'ongaku' else 16)
    DAY = False
    pairs.convert('RGB').save(os.path.join(out_dir, 'ondea-auto-icons.png'))
    path = os.path.join(out_dir, 'ondea-glass-icon-board.png')
    board.convert('RGB').save(path)
    print(f'Preview written to {path}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--font', help='Inter Display Bold (banner)')
    ap.add_argument('--preview', metavar='DIR', help='only write a preview board')
    args = ap.parse_args()
    if args.preview:
        preview(args.preview)
        return
    res = 'android/app/src/main/res'
    for d in ['assets/icons/palettes', f'{res}/mipmap-anydpi-v26', f'{res}/drawable',
              'docs/images', 'windows/runner/resources']:
        os.makedirs(d, exist_ok=True)

    assert max_radius_dp() <= 33, max_radius_dp()

    for theme, (_, top, bottom) in THEMES.items():
        base = 'ic_launcher' if theme == 'ongaku' else f'ic_launcher_{theme}'
        fore = 'ic_launcher_adaptive_fore' if theme == 'ongaku' else f'ic_launcher_{theme}_fore'
        glass = theme in GLASS
        big_tile = tile(1024, theme)
        big_round = tile(1024, theme, 'circle')
        big_fore = glass_foreground(1024, theme) if glass else foreground(1024, theme)
        big_back = glass_background(1024, theme) if glass else None
        back = 'ic_launcher_adaptive_back' if theme == 'ongaku' else f'ic_launcher_{theme}_back'
        for dens, f in DENSITIES.items():
            dd = f'{res}/mipmap-{dens}'
            os.makedirs(dd, exist_ok=True)
            big_tile.resize((round(48 * f),) * 2, Image.LANCZOS).save(f'{dd}/{base}.png', optimize=True)
            big_round.resize((round(48 * f),) * 2, Image.LANCZOS).save(f'{dd}/{base}_round.png', optimize=True)
            big_fore.resize((round(108 * f),) * 2, Image.LANCZOS).save(f'{dd}/{fore}.png', optimize=True)
            if glass:
                big_back.resize((round(108 * f),) * 2, Image.LANCZOS).save(f'{dd}/{back}.png', optimize=True)
        bgname = f'ondea_icon_bg_{theme}'
        if glass:
            # The aurora night is a bitmap; no gradient drawable.
            background = f'mipmap/{back}'
            if os.path.exists(f'{res}/drawable/{bgname}.xml'):
                os.remove(f'{res}/drawable/{bgname}.xml')
        else:
            background = f'drawable/{bgname}'
            with open(f'{res}/drawable/{bgname}.xml', 'w') as x:
                x.write(gradient_xml(top, bottom))
        for suffix in ('', '_round'):
            with open(f'{res}/mipmap-anydpi-v26/{base}{suffix}.xml', 'w') as x:
                x.write(adaptive_xml(background, fore))
        big_tile.resize((192, 192), Image.LANCZOS).save(
            f'assets/icons/palettes/{theme}.png', optimize=True)

    # The "_auto" icons (theme mode Système): day tile in mipmap-<dpi>,
    # night tile in mipmap-night-<dpi>; the launcher picks with the phone.
    global DAY
    for theme in THEMES:
        name = 'ic_launcher_auto' if theme == 'ongaku' else f'ic_launcher_{theme}_auto'
        for day in (True, False):
            DAY = day
            big_tile = tile(1024, theme)
            big_round = tile(1024, theme, 'circle')
            big_fore = glass_foreground(1024, theme)
            big_back = glass_background(1024, theme)
            for dens, f in DENSITIES.items():
                dd = f'{res}/mipmap-{dens}' if day else f'{res}/mipmap-night-{dens}'
                os.makedirs(dd, exist_ok=True)
                big_tile.resize((round(48 * f),) * 2, Image.LANCZOS).save(f'{dd}/{name}.png', optimize=True)
                big_round.resize((round(48 * f),) * 2, Image.LANCZOS).save(f'{dd}/{name}_round.png', optimize=True)
                big_fore.resize((round(108 * f),) * 2, Image.LANCZOS).save(f'{dd}/{name}_fore.png', optimize=True)
                big_back.resize((round(108 * f),) * 2, Image.LANCZOS).save(f'{dd}/{name}_back.png', optimize=True)
        DAY = False
        for suffix in ('', '_round'):
            with open(f'{res}/mipmap-anydpi-v26/{name}{suffix}.xml', 'w') as x:
                x.write(adaptive_xml(f'mipmap/{name}_back', f'{name}_fore'))

    mono = monochrome(1024)
    for dens, f in DENSITIES.items():
        mono.resize((round(108 * f),) * 2, Image.LANCZOS).save(
            f'{res}/mipmap-{dens}/ic_launcher_monochrome.png', optimize=True)
        # Notification icon: 24 dp, the wave within 20 dp.
        silhouette(round(24 * f), 20 / 24).save(
            f'{res}/drawable-{dens}/ic_launcher_foreground.png', optimize=True)

    icon = tile(1024, 'ongaku')
    icon.save('assets/icons/ondea_icon.png', optimize=True)
    icon.resize((512, 512), Image.LANCZOS).save('docs/images/ondea-icon.png', optimize=True)
    icon.resize((192, 192), Image.LANCZOS).save('assets/icons/ic_launcher.png', optimize=True)
    silhouette(128, 0.92).save('assets/icons/ondea_glyph.png', optimize=True)
    # Windows: the PNG is the Android xxxhdpi icon, byte for byte (upstream's
    # icon check), the ICO carries every size Windows scales to.
    with open(f'{res}/mipmap-xxxhdpi/ic_launcher.png', 'rb') as src:
        data = src.read()
    with open('windows/runner/resources/app_icon.png', 'wb') as dst:
        dst.write(data)
    icon.resize((256, 256), Image.LANCZOS).save(
        'windows/runner/resources/app_icon.ico',
        sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    banner('assets/icons/ondea_banner.png', find_font(args.font), icon)
    print(f'Breeze icons written (strokes reach {max_radius_dp():.1f} dp of the 33 dp safe zone)')


if __name__ == '__main__':
    main()
