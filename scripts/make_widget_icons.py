#!/usr/bin/env python3
"""Breeze 2.3: icons of the home screen widgets, as Android vector drawables.

The same glyphs as in the app (Flutter's Material Icons font, rounded set,
Apache 2.0), taken from the font of the Flutter SDK so both stay alike:

    python3 scripts/make_widget_icons.py /path/to/flutter

Needs fontTools (pip install fonttools). Writes
packages/ongaku_android/android/src/main/res/drawable/breeze_w_ic_*.xml.
Run again only to add or change an icon; the results are committed.
"""
import os
import re
import sys

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

# drawable name: Flutter icon name (lib/src/material/icons.dart).
ICONS = {
    'play': 'play_arrow_rounded',
    'pause': 'pause_rounded',
    'next': 'skip_next_rounded',
    'previous': 'skip_previous_rounded',
    'star': 'star_rounded',
    'star_outline': 'star_border_rounded',
    'mix': 'auto_awesome_rounded',
    'offline_radio': 'wifi_off_rounded',
    'open': 'chevron_right_rounded',
}

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(
    HERE, '..', 'packages', 'ongaku_android', 'android', 'src', 'main', 'res',
    'drawable')


def codepoints(flutter):
    source = open(os.path.join(
        flutter, 'packages', 'flutter', 'lib', 'src', 'material',
        'icons.dart'), encoding='utf-8').read()
    found = {}
    for name in ICONS.values():
        match = re.search(
            r'static const IconData %s = IconData\(\s*(0x[0-9a-f]+)' % name,
            source)
        if not match:
            sys.exit('No icon named %s in icons.dart' % name)
        found[name] = int(match.group(1), 16)
    return found


def main():
    flutter = sys.argv[1] if len(sys.argv) > 1 else os.environ.get(
        'FLUTTER_ROOT', '')
    font = TTFont(os.path.join(
        flutter, 'bin', 'cache', 'artifacts', 'material_fonts',
        'MaterialIcons-Regular.otf'))
    glyphs = font.getGlyphSet()
    cmap = font.getBestCmap()
    em = font['head'].unitsPerEm
    points = codepoints(flutter)
    for drawable, name in ICONS.items():
        glyph = glyphs[cmap[points[name]]]
        bounds = BoundsPen(glyphs)
        glyph.draw(bounds)
        # The glyph box is the em square, y up: flip it into a 24 x 24 view.
        scale = 24.0 / em
        pen = SVGPathPen(glyphs, ntos=lambda v: ('%.2f' % v).rstrip('0').rstrip('.'))
        glyph.draw(TransformPen(pen, (scale, 0, 0, -scale, 0, 24)))
        path = pen.getCommands()
        target = os.path.join(OUT, 'breeze_w_ic_%s.xml' % drawable)
        with open(target, 'w', encoding='utf-8') as out:
            out.write('''<?xml version="1.0" encoding="utf-8"?>
<!-- Breeze widget icon: Material Icons "%s" (Apache 2.0), made by
     scripts/make_widget_icons.py. White: tinted by the widget. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#FFFFFFFF"
        android:pathData="%s" />
</vector>
''' % (name, path))
        print(drawable, name, 'em', em, 'bounds', bounds.bounds)


if __name__ == '__main__':
    main()
