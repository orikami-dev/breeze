#!/usr/bin/env python3
"""Breeze 3.0.1: the Android Auto icons and tiles, as vector drawables.

The car shows Breeze with the same glyphs as the app (Flutter's Material
Icons font, rounded set, Apache 2.0) and the same gradients as the phone's
Explore tiles, mood chips and mix covers:

    python3 scripts/make_auto_art.py /path/to/flutter

Needs fontTools (pip install fonttools). Writes into
android/app/src/main/res/drawable/:

* ic_breeze_auto_*.xml: tab and category icons, white on transparent
  (Android Auto tints them: tabs and "category" rows want monochrome);
* ic_breeze_action_*.xml: the player's custom buttons (J'aime, Aléatoire,
  Répéter, Enchaînement), white, the "off" state at half opacity;
* breeze_auto_tile_*.xml: square tiles in colour (gradient, soft disc, top
  sheen, white glyph): home shortcuts, moods and genres of Explorer;
* breeze_auto_cover_*.xml: the placeholder cover of an item without
  artwork (the app's placeholder: a dark square and a faint glyph).

The gradients of moods and genres are read from
lib/ongaku/explore/explore_tiles.dart, so the car follows the phone.
Run again after changing an icon or a colour; the results are committed.
`scripts/auto_contact_sheet.py` draws them all on one sheet.
"""
import os
import re
import sys

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..')
OUT = os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res', 'drawable')

# Tabs and categories: drawable suffix -> Material icon (rounded set).
MONO = {
    'home': 'home_rounded',
    'explore': 'explore_rounded',
    'library': 'library_music_rounded',
    'radio': 'radio_rounded',
    'playlists': 'queue_music_rounded',
    'artists': 'mic_none_rounded',
    'albums': 'album_rounded',
    'songs': 'music_note_rounded',
    'liked': 'star_rounded',
    'downloads': 'arrow_circle_down_rounded',
    'local': 'folder_rounded',
    'recents': 'history_rounded',
    'podcasts': 'podcasts_rounded',
    'queue': 'playlist_play_rounded',
    'shuffle': 'shuffle_rounded',
    'mix': 'auto_awesome_rounded',
    'offline_radio': 'wifi_off_rounded',
    'servers': 'dns_rounded',
    'free_music': 'public_rounded',
    'releases': 'notifications_active_rounded',
    'moods': 'mood_rounded',
}

# Player buttons: suffix -> (icon, opacity). Off states at half opacity, as
# Android for Cars asks ("provide alternative icon styles").
ACTIONS = {
    'like': ('star_rounded', 1.0),
    'like_off': ('star_border_rounded', 1.0),
    'shuffle': ('shuffle_rounded', 1.0),
    'shuffle_off': ('shuffle_rounded', 0.5),
    'repeat': ('repeat_rounded', 1.0),
    'repeat_one': ('repeat_one_rounded', 1.0),
    'repeat_off': ('repeat_rounded', 0.5),
    'crossfade': ('all_inclusive_rounded', 1.0),
    'crossfade_off': ('all_inclusive_rounded', 0.5),
}

ACCENT = '#FF2E7E'  # ongakuAccent, the default accent of the app.

# Home and library tiles: suffix -> (icon, start, end).
SHORTCUTS = {
    'shuffle': ('shuffle_rounded', ACCENT, '#8E2DE2'),
    'mix': ('auto_awesome_rounded', '#FF5F6D', '#8E2DE2'),  # mixColors(1)
    'offline_radio': ('wifi_off_rounded', '#00C9A7', '#2C73D2'),
    'queue': ('playlist_play_rounded', '#5E5CE6', '#BF5AF2'),
    'liked': ('star_rounded', ACCENT, '#A3205A'),
    'local': ('folder_rounded', '#5AC8FA', '#007AFF'),
    'podcasts': ('podcasts_rounded', '#8E44EC', '#D05CE3'),
    'radio': ('radio_rounded', '#5E5CE6', '#BF5AF2'),
    'downloads': ('arrow_circle_down_rounded', '#34C759', '#1E7A44'),
    'recents': ('history_rounded', '#FF9F0A', '#FF375F'),
    'releases': ('notifications_active_rounded', '#FFB347', '#E94E77'),
    'servers': ('dns_rounded', '#7F7FD5', '#3F4C6B'),
    'free_music': ('public_rounded', '#11998E', '#38EF7D'),
}

# Genres have no glyph on the phone (title and disc only); the car puts the
# title under the tile, so each gets one.
GENRE_ICONS = {
    'pop': 'star_rounded',
    'hiphop': 'headphones_rounded',
    'rapfr': 'mic_rounded',
    'electro': 'graphic_eq_rounded',
    'rock': 'electric_bolt_rounded',
    'rnb': 'favorite_rounded',
    'chanson': 'music_note_rounded',
    'jazz': 'nightlife_rounded',
    'classical': 'piano_rounded',
    'lofi': 'coffee_rounded',
    'latin': 'wb_sunny_rounded',
    'kpop': 'auto_awesome_rounded',
    'afro': 'surround_sound_rounded',
    'reggae': 'waves_rounded',
    'metal': 'whatshot_rounded',
    'sleep': 'bedtime_rounded',
}

# Placeholder covers: suffix -> icon.
COVERS = {
    'song': 'music_note_rounded',
    'playlist': 'queue_music_rounded',
    'album': 'album_rounded',
    'artist': 'person_rounded',
    'radio': 'radio_rounded',
    'podcast': 'podcasts_rounded',
}

NUM = re.compile(r'-?\d+(?:\.\d+)?')


def fmt(value):
    return ('%.2f' % value).rstrip('0').rstrip('.')


def explore_colours():
    """Moods and genres of the phone: key -> (icon or None, start, end)."""
    source = open(os.path.join(
        ROOT, 'lib', 'ongaku', 'explore', 'explore_tiles.dart'),
        encoding='utf-8').read()
    moods = {}
    for match in re.finditer(
            r"OndeaMood\(\s*'(\w+)',\s*Icons\.(\w+),\s*\[\s*Color\(0xFF"
            r"([0-9A-Fa-f]{6})\),\s*Color\(0xFF([0-9A-Fa-f]{6})\)", source):
        key, icon, start, end = match.groups()
        moods[key] = (icon, '#' + start.upper(), '#' + end.upper())
    genres = {}
    for match in re.finditer(
            r"OndeaGenre\(\s*'(\w+)',\s*\[\s*Color\(0xFF([0-9A-Fa-f]{6})\),"
            r"\s*Color\(0xFF([0-9A-Fa-f]{6})\),?\s*\]", source):
        key, start, end = match.groups()
        genres[key] = (GENRE_ICONS[key], '#' + start.upper(),
                       '#' + end.upper())
    if len(moods) != 6 or len(genres) != 16:
        sys.exit('explore_tiles.dart: %d moods, %d genres' % (
            len(moods), len(genres)))
    return moods, genres


class Glyphs:
    def __init__(self, flutter):
        self.font = TTFont(os.path.join(
            flutter, 'bin', 'cache', 'artifacts', 'material_fonts',
            'MaterialIcons-Regular.otf'))
        self.glyphs = self.font.getGlyphSet()
        self.cmap = self.font.getBestCmap()
        self.em = self.font['head'].unitsPerEm
        self.source = open(os.path.join(
            flutter, 'packages', 'flutter', 'lib', 'src', 'material',
            'icons.dart'), encoding='utf-8').read()

    def path(self, name, size, dx=0.0, dy=0.0):
        """SVG path of icon [name] drawn in a [size] square at (dx, dy)."""
        match = re.search(
            r'static const IconData %s = IconData\(\s*(0x[0-9a-f]+)' % name,
            self.source)
        if not match:
            sys.exit('No icon named %s in icons.dart' % name)
        glyph = self.glyphs[self.cmap[int(match.group(1), 16)]]
        scale = size / self.em
        pen = SVGPathPen(self.glyphs, ntos=fmt)
        # Font units, y up: flip into the box.
        glyph.draw(TransformPen(pen, (scale, 0, 0, -scale, dx, dy + size)))
        return pen.getCommands()


def write(name, body):
    with open(os.path.join(OUT, name + '.xml'), 'w', encoding='utf-8') as out:
        out.write(body)


def mono(glyphs, suffix, icon, alpha=1.0, prefix='ic_breeze_auto_'):
    write(prefix + suffix, '''<?xml version="1.0" encoding="utf-8"?>
<!-- Breeze 3.0.1 (Android Auto): Material Icons "%s" (Apache 2.0), made by
     scripts/make_auto_art.py. White: the car tints it. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp"
    android:height="24dp"
    android:viewportWidth="24"
    android:viewportHeight="24">
    <path
        android:fillColor="#FFFFFFFF"
        android:fillAlpha="%s"
        android:pathData="%s" />
</vector>
''' % (icon, fmt(alpha), glyphs.path(icon, 24)))


def tile(glyphs, name, icon, start, end, comment):
    """A 128 x 128 tile: diagonal gradient, soft disc low right, top sheen,
    the glyph in white in the middle (Android Auto rounds the corners)."""
    glyph = glyphs.path(icon, 56, 36, 36)
    write(name, '''<?xml version="1.0" encoding="utf-8"?>
<!-- Breeze 3.0.1 (Android Auto): %s. Made by scripts/make_auto_art.py
     (glyph: Material Icons "%s", Apache 2.0). -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="128dp"
    android:height="128dp"
    android:viewportWidth="128"
    android:viewportHeight="128">
    <path android:pathData="M0,0h128v128h-128z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="0"
                android:startY="0"
                android:endX="128"
                android:endY="128"
                android:startColor="#FF%s"
                android:endColor="#FF%s" />
        </aapt:attr>
    </path>
    <path
        android:fillColor="#21FFFFFF"
        android:pathData="M30,109a67,67 0,1 1,134 0a67,67 0,1 1,-134 0" />
    <path android:pathData="M0,0h128v64h-128z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="0"
                android:startY="0"
                android:endX="0"
                android:endY="64"
                android:startColor="#2EFFFFFF"
                android:endColor="#00FFFFFF" />
        </aapt:attr>
    </path>
    <path
        android:fillColor="#E6FFFFFF"
        android:pathData="%s" />
</vector>
''' % (comment, icon, start[1:], end[1:], glyph))


def cover(glyphs, suffix, icon):
    glyph = glyphs.path(icon, 48, 40, 40)
    write('breeze_auto_cover_' + suffix, '''<?xml version="1.0" encoding="utf-8"?>
<!-- Breeze 3.0.1 (Android Auto): cover of an item without artwork, the
     app's placeholder (OngakuCoverImage). Made by scripts/make_auto_art.py
     (glyph: Material Icons "%s", Apache 2.0). -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:aapt="http://schemas.android.com/aapt"
    android:width="128dp"
    android:height="128dp"
    android:viewportWidth="128"
    android:viewportHeight="128">
    <path android:pathData="M0,0h128v128h-128z">
        <aapt:attr name="android:fillColor">
            <gradient
                android:type="linear"
                android:startX="0"
                android:startY="0"
                android:endX="0"
                android:endY="128"
                android:startColor="#FF3A3A3E"
                android:endColor="#FF242427" />
        </aapt:attr>
    </path>
    <path
        android:fillColor="#4DFFFFFF"
        android:pathData="%s" />
</vector>
''' % (icon, glyph))


def main():
    flutter = sys.argv[1] if len(sys.argv) > 1 else os.environ.get(
        'FLUTTER_ROOT', '')
    glyphs = Glyphs(flutter)
    for suffix, icon in MONO.items():
        mono(glyphs, suffix, icon)
    for suffix, (icon, alpha) in ACTIONS.items():
        mono(glyphs, suffix, icon, alpha, prefix='ic_breeze_action_')
    for suffix, (icon, start, end) in SHORTCUTS.items():
        tile(glyphs, 'breeze_auto_tile_' + suffix, icon, start, end,
             'shortcut tile "%s"' % suffix)
    moods, genres = explore_colours()
    for key, (icon, start, end) in moods.items():
        tile(glyphs, 'breeze_auto_mood_' + key, icon, start, end,
             'mood tile "%s" (colours of explore_tiles.dart)' % key)
    for key, (icon, start, end) in genres.items():
        tile(glyphs, 'breeze_auto_genre_' + key, icon, start, end,
             'genre tile "%s" (colours of explore_tiles.dart)' % key)
    for suffix, icon in COVERS.items():
        cover(glyphs, suffix, icon)
    print('icons', len(MONO), 'actions', len(ACTIONS), 'tiles',
          len(SHORTCUTS) + len(moods) + len(genres), 'covers', len(COVERS))


if __name__ == '__main__':
    main()
