#!/usr/bin/env python3
"""Breeze 3.0.1: one sheet with every Android Auto icon and tile.

Reads the committed vector drawables (made by scripts/make_auto_art.py),
turns each into SVG (same paths, same gradients) and lets headless Chrome
draw them on Android Auto's black, the tiles with rounded corners and
their title below as the car shows them:

    python3 scripts/auto_contact_sheet.py OUT.png [google-chrome]

Not a device screenshot: what the car does around the pictures (layout,
fonts, tinting) is only suggested.
"""
import html
import os
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, '..', 'android', 'app', 'src', 'main', 'res',
                   'drawable')
A = '{http://schemas.android.com/apk/res/android}'

LABELS = {
    'tile_shuffle': 'Lecture aléatoire', 'tile_mix': 'Mix du jour',
    'tile_offline_radio': 'Radio hors ligne', 'tile_queue': 'À suivre',
    'tile_liked': 'Titres favoris', 'tile_local': 'Fichiers locaux',
    'tile_podcasts': 'Podcasts', 'tile_radio': 'Radios',
    'tile_downloads': 'Téléchargés', 'tile_recents': 'Écoutés récemment',
    'tile_releases': 'Sorties', 'tile_servers': 'Serveurs',
    'tile_free_music': 'Musique libre',
    'mood_energy': 'Énergie', 'mood_relax': 'Détente', 'mood_focus':
    'Concentration', 'mood_workout': 'Sport', 'mood_party': 'Soirée',
    'mood_commute': 'Route', 'genre_rapfr': 'Rap français', 'genre_electro':
    'Électro', 'genre_rnb': 'R&B et soul', 'genre_classical': 'Classique',
    'genre_latin': 'Latino', 'genre_chanson': 'Variété française',
    'genre_sleep': 'Sommeil', 'genre_hiphop': 'Hip-hop', 'genre_kpop':
    'K-pop', 'genre_lofi': 'Lo-fi',
}


def colour(value):
    """#AARRGGBB or #RRGGBB -> (css colour, opacity)."""
    value = value.lstrip('#')
    if len(value) == 8:
        return '#' + value[2:], int(value[:2], 16) / 255
    return '#' + value, 1.0


_ids = iter(range(1, 1 << 30))


def to_svg(path, size):
    root = ET.parse(path).getroot()
    vw = root.get(A + 'viewportWidth')
    vh = root.get(A + 'viewportHeight')
    defs, body = [], []
    for node in root.findall('path'):
        data = node.get(A + 'pathData')
        fill_alpha = float(node.get(A + 'fillAlpha') or 1)
        fill = node.get(A + 'fillColor')
        if fill:
            css, alpha = colour(fill)
            body.append('<path d="%s" fill="%s" fill-opacity="%.3f"/>' % (
                data, css, alpha * fill_alpha))
            continue
        gradient = node.find('.//gradient')
        start, start_a = colour(gradient.get(A + 'startColor'))
        end, end_a = colour(gradient.get(A + 'endColor'))
        gid = 'g%d' % next(_ids)
        defs.append(
            '<linearGradient id="%s" gradientUnits="userSpaceOnUse" '
            'x1="%s" y1="%s" x2="%s" y2="%s"><stop offset="0" '
            'stop-color="%s" stop-opacity="%.3f"/><stop offset="1" '
            'stop-color="%s" stop-opacity="%.3f"/></linearGradient>' % (
                gid, gradient.get(A + 'startX'), gradient.get(A + 'startY'),
                gradient.get(A + 'endX'), gradient.get(A + 'endY'), start,
                start_a, end, end_a))
        body.append('<path d="%s" fill="url(#%s)"/>' % (data, gid))
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" '
            'viewBox="0 0 %s %s"><defs>%s</defs>%s</svg>' % (
                size, size, vw, vh, ''.join(defs), ''.join(body)))


def section(title, names, kind):
    cells = []
    for name in names:
        path = os.path.join(RES, name + '.xml')
        key = re.sub(r'^(breeze_auto_|ic_breeze_auto_|ic_breeze_action_)',
                     '', name)
        label = LABELS.get(key) or key.replace('genre_', '').replace('_', ' ').capitalize()
        if kind == 'tile':
            art = '<div class="tile">%s</div>' % to_svg(path, 132)
        else:
            art = '<div class="icon">%s</div>' % to_svg(path, 40)
        cells.append('<div class="cell">%s<div class="label">%s</div>'
                     '</div>' % (art, html.escape(label)))
    row = 'row icons' if kind == 'icon' else 'row'
    return '<h2>%s</h2><div class="%s">%s</div>' % (
        html.escape(title), row, ''.join(cells))


def names(prefix):
    return sorted(f[:-4] for f in os.listdir(RES)
                  if f.startswith(prefix) and f.endswith('.xml'))


def main():
    out = os.path.abspath(sys.argv[1])
    chrome = sys.argv[2] if len(sys.argv) > 2 else 'google-chrome'
    page = '''<!doctype html><meta charset="utf-8"><style>
body{margin:0;padding:28px 36px;background:#000;color:#fff;
font-family:Roboto,"Noto Sans",sans-serif;width:1500px}
h1{font-size:26px;margin:0 0 4px}p{color:#9a9aa0;margin:0 0 10px}
h2{font-size:17px;color:#c8c8cc;margin:22px 0 10px;font-weight:500}
.row{display:grid;grid-template-columns:repeat(10,132px);gap:16px 18px}
.row.icons{grid-template-columns:repeat(14,92px)}
.cell{display:block}.tile{width:132px;height:132px;border-radius:16px;
overflow:hidden}.tile svg,.icon svg{display:block}
.cell{text-align:center}.icon{height:56px;display:flex;
align-items:center;justify-content:center;background:#1f1f22;
border-radius:12px}
.label{font-size:13px;line-height:18px;height:18px;margin-top:6px;
color:#e8e8ea;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
</style><h1>Breeze · Android Auto</h1>
<p>Vector drawables of android/app/src/main/res/drawable, drawn as SVG on
the car's black (not a car screenshot).</p>'''
    page += section('Onglets et catégories (blanc, teinté par la voiture)',
                    names('ic_breeze_auto_'), 'icon')
    page += section('Boutons du lecteur (désactivé : demi-opacité)',
                    names('ic_breeze_action_'), 'icon')
    page += section('Raccourcis (Accueil, Bibliothèque)',
                    names('breeze_auto_tile_'), 'tile')
    page += section('Explorer · Humeurs et moments',
                    names('breeze_auto_mood_'), 'tile')
    page += section('Explorer · Genres', names('breeze_auto_genre_'), 'tile')
    page += section('Pochettes manquantes', names('breeze_auto_cover_'),
                    'tile')
    with tempfile.TemporaryDirectory() as tmp:
        source = os.path.join(tmp, 'sheet.html')
        with open(source, 'w', encoding='utf-8') as f:
            f.write(page)
        subprocess.run([
            chrome, '--headless', '--disable-gpu', '--no-sandbox',
            '--hide-scrollbars', '--force-device-scale-factor=1',
            '--window-size=1572,1700', '--screenshot=' + out,
            'file://' + source], check=True, capture_output=True)
    print(out)


if __name__ == '__main__':
    main()
