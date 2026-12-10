#!/usr/bin/env python3
"""Breeze 2.3: mock-ups of the home screen widgets, without a phone.

NOT device screenshots: the widgets' own layout XML is translated to HTML
and drawn by headless Chrome over sample wallpapers. Nothing is copied by
hand, so the mock-ups cannot drift from what ships:

  - layouts, drawables, sizes, colours and texts are read from
    packages/ongaku_android/android/src/main/res;
  - which layout a size gets, and what it hides, is read from WidgetLogic.kt
    (the variant tables) and picked with Android's own rule;
  - the glass colours come from the app's Dart code (widget_glass.dart),
    dumped by test/breeze_widgets_test.dart:

      BREEZE_WIDGET_STYLES=/tmp/styles.json \
          flutter test test/breeze_widgets_test.dart --plain-name 'styles for'
      python3 scripts/widget_mocks.py /tmp/styles.json OUT_DIR
      python3 scripts/widget_mocks.py /tmp/styles.json --previews

What this script does itself is what NowPlayingWidgets.kt does on the phone:
set texts, visibilities and tints on the views (scene(), kept in the same
order as the Kotlin code). Fonts are Roboto (a Samsung phone draws its own),
the launcher's corner radius is a guess (SYSTEM_RADIUS), and there is no
blur on a real widget either.

--previews writes the previewImage of the three widgets
(res/drawable-nodpi/breeze_w_preview_*.webp).

Needs Pillow and google-chrome; Roboto comes from the Flutter SDK
(FLUTTER_ROOT, or `flutter` on the PATH).
"""
import html
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
PLUGIN = os.path.join(ROOT, 'packages', 'ongaku_android', 'android', 'src', 'main')
RES = os.path.join(PLUGIN, 'res')
LOGIC = os.path.join(PLUGIN, 'kotlin', 'dev', 'orikami', 'breeze', 'platform', 'WidgetLogic.kt')
A = '{http://schemas.android.com/apk/res/android}'

# The launcher's widget corners on Android 12+ (system_app_widget_*_radius).
# Not known without the phone: Pixel uses 28 / 20dp, AOSP 16 / 8dp.
SYSTEM_RADIUS = {'system_app_widget_background_radius': 24.0, 'system_app_widget_inner_radius': 16.0}
SCALE = 2  # pixels per dp in the pictures


# ------------------------------------------------------------------ resources

class Resources:
    """values/ with the overlays a phone in portrait would apply."""

    def __init__(self, night, language='fr'):
        self.night = night
        self.dimens, self.colors, self.strings = {}, {}, {}
        folders = ['values', 'values-v31', 'values-h480dp']
        if night:
            folders.append('values-night')
        if language != 'en':
            folders.append('values-' + language)
        for folder in folders:
            path = os.path.join(RES, folder)
            if not os.path.isdir(path):
                continue
            for name in sorted(os.listdir(path)):
                root = ET.parse(os.path.join(path, name)).getroot()
                for node in root:
                    target = {'dimen': self.dimens, 'color': self.colors, 'string': self.strings}.get(node.tag)
                    if target is not None:
                        target[node.get('name')] = (node.text or '').strip()

    def dimen(self, value):
        """A size in dp (sp counted as dp: font scale 1)."""
        value = value.strip()
        if value.startswith('@android:dimen/'):
            return SYSTEM_RADIUS[value.split('/')[1]]
        if value.startswith('@dimen/'):
            return self.dimen(self.dimens[value.split('/')[1]])
        match = re.fullmatch(r'(-?[\d.]+)(dp|sp|dip)', value)
        if not match:
            raise ValueError('not a size: %r' % value)
        return float(match.group(1))

    def color(self, value):
        """(r, g, b, a) with a from 0 to 1."""
        value = value.strip()
        if value.startswith('@color/'):
            return self.color(self.colors[value.split('/')[1]])
        if value.startswith('@android:color/transparent'):
            return (0, 0, 0, 0.0)
        digits = value.lstrip('#')
        if len(digits) == 6:
            digits = 'FF' + digits
        number = int(digits, 16)
        return ((number >> 16) & 255, (number >> 8) & 255, number & 255, ((number >> 24) & 255) / 255.0)

    def string(self, value):
        if value.startswith('@string/'):
            text = self.strings[value.split('/')[1]]
            return text.replace("\\'", "'")
        return value


def argb(number):
    number &= 0xFFFFFFFF
    return ((number >> 16) & 255, (number >> 8) & 255, number & 255, ((number >> 24) & 255) / 255.0)


def css(color):
    r, g, b, a = color
    return 'rgba(%d,%d,%d,%.4f)' % (r, g, b, a)


def with_alpha(color, alpha):
    return (color[0], color[1], color[2], alpha)


# ------------------------------------------------------------- WidgetLogic.kt

def read_variants():
    """The variant tables of WidgetLogic.kt: {'compact': [...], ...}."""
    source = open(LOGIC, encoding='utf-8').read()
    tables = {}
    for name in ('compact', 'player', 'shortcuts'):
        match = re.search(r'val %s: List<WidgetVariant> = (.*?)\n    \)\n' % name, source, re.S)
        body = match.group(1)
        variants = []
        if body.startswith('compact +'):
            variants.extend(tables['compact'])
        for line in re.findall(r'WidgetVariant\((.*?)\)', body):
            parts = [part.strip() for part in line.split(',')]
            variant = {
                'min_width': int(parts[0]), 'min_height': int(parts[1]),
                'layout': parts[2].split('.')[1],
                'texts': True, 'previous': True, 'next': True, 'like': True,
                'times': False, 'chips': 4, 'labels': True, 'brief': False,
            }
            for part in parts[3:]:
                key, value = [side.strip() for side in part.split('=')]
                variant[key] = {'true': True, 'false': False}.get(value, value)
                if key == 'chips':
                    variant[key] = int(value)
            variants.append(variant)
        tables[name] = variants
    return tables


def pick(variants, width, height):
    """WidgetLogic.pick, which is RemoteViews.findBestFitLayout."""
    import math
    best, best_distance = None, None
    for variant in variants:
        if not (math.ceil(width) + 1 > variant['min_width'] and math.ceil(height) + 1 > variant['min_height']):
            continue
        distance = (width - variant['min_width']) ** 2 + (height - variant['min_height']) ** 2
        if best is None or distance < best_distance:
            best, best_distance = variant, distance
    return best or min(variants, key=lambda v: v['min_width'] * v['min_height'])


LAYOUT_FILES = {
    'PILL': 'breeze_widget_pill', 'SQUARE': 'breeze_widget_square', 'LOW': 'breeze_widget_low',
    'WIDE': 'breeze_widget_wide', 'TALL': 'breeze_widget_tall',
    'SHORTCUTS_ROW': 'breeze_widget_shortcuts_row', 'SHORTCUTS_GRID': 'breeze_widget_shortcuts_grid',
}


# ---------------------------------------------------- what the Kotlin code sets

def elapsed(ms):
    """DateUtils.formatElapsedTime."""
    seconds = int(ms // 1000)
    hours, minutes, seconds = seconds // 3600, (seconds % 3600) // 60, seconds % 60
    return '%d:%02d:%02d' % (hours, minutes, seconds) if hours else '%02d:%02d' % (minutes, seconds)


def scene(variant, state, style, night, res, art_files):
    """NowPlayingWidgets.Scene.draw: per view id, what is set on it."""
    glass = style['night' if night else 'day']
    colors = {key: argb(value) for key, value in glass.items() if key != 'surfaceAlpha'}
    o = {}

    def put(view, **values):
        o.setdefault(view, {}).update(values)

    def image(view, color):
        put(view, tint=color)

    def text_color(view, color):
        put(view, color=color)

    suffix = '_night' if night else '_day'
    image('breeze_w_fill', with_alpha(colors['surface'], glass['surfaceAlpha'] / 255.0))
    image('breeze_w_sheen', res.color('@color/breeze_w_sheen' + suffix))
    image('breeze_w_rim', res.color('@color/breeze_w_rim' + suffix))

    layout = variant['layout']
    has_item = state.get('hasItem', False)
    playing = state.get('playing', False)
    can_play = has_item or state.get('resumable', False)
    app_name = res.string('@string/ongaku_widget_name')
    ghost = with_alpha(colors['text'], 0x1F / 255.0)

    if layout.startswith('SHORTCUTS'):
        for chip in ('mix', 'favorites', 'offline', 'resume'):
            image('breeze_w_chip_%s_bg' % chip, ghost)
            image('breeze_w_chip_%s_icon' % chip, colors['text'])
            put('breeze_w_chip_%s_label' % chip, color=colors['text'],
                visibility='visible' if variant['labels'] else 'gone')
        every = 'visible' if variant['chips'] >= 4 else 'gone'
        put('breeze_w_chip_favorites', visibility=every)
        put('breeze_w_chip_offline', visibility=every)
        brief = variant['brief']
        put('breeze_w_chip_mix_label', text=res.string(
            '@string/breeze_w_sc_mix_short' if brief else '@string/breeze_w_sc_mix'))
        resume = '@string/breeze_w_play' if brief else '@string/breeze_w_resume'
        put('breeze_w_chip_resume_label', text=res.string('@string/breeze_w_pause' if playing else resume))
        put('breeze_w_chip_resume_icon', src='breeze_w_ic_pause' if playing else 'breeze_w_ic_play')
        return o

    square = layout == 'SQUARE'
    art = None
    if has_item and state.get('art'):
        if layout in ('TALL', 'WIDE'):
            art = art_files[state['art']]['large']
        else:
            art = art_files[state['art']]['plain']
    if art:
        put('breeze_w_art', bitmap=art, visibility='visible')
        put('breeze_w_logo', visibility='gone')
    else:
        put('breeze_w_art', visibility='gone')
        put('breeze_w_logo', visibility='visible')
        image('breeze_w_logo_tile', colors['accent'])
        image('breeze_w_logo_glyph', colors['onAccent'])
    over_art = square and art is not None
    if square:
        put('breeze_w_scrim', visibility='visible' if over_art else 'invisible')

    if has_item:
        title = state.get('title') or app_name
        subtitle = state.get('artist') or app_name
    else:
        title = app_name
        subtitle = res.string('@string/breeze_w_resume' if state.get('resumable') else '@string/breeze_w_open')
    put('breeze_w_title', text=title)
    put('breeze_w_artist', text=subtitle)
    if over_art:
        white = res.color('@color/breeze_w_on_art')
        text_color('breeze_w_title', white)
        text_color('breeze_w_artist', white)
    else:
        text_color('breeze_w_title', colors['text'])
        text_color('breeze_w_artist', colors['textSecondary'])
    put('breeze_w_texts', visibility='visible' if variant['texts'] else 'invisible')

    if not can_play:
        play_icon = 'breeze_w_ic_open'
    elif playing:
        play_icon = 'breeze_w_ic_pause'
    else:
        play_icon = 'breeze_w_ic_play'
    put('breeze_w_play_icon', src=play_icon)
    if over_art:
        image('breeze_w_play_bg', res.color('@color/breeze_w_on_art'))
        image('breeze_w_play_icon', res.color('@color/breeze_w_on_art_glyph'))
    else:
        image('breeze_w_play_bg', colors['accent'])
        image('breeze_w_play_icon', colors['onAccent'])
    if square:
        return o

    skips = has_item and not state.get('live', False)
    skip_color = with_alpha(colors['text'], 1.0 if skips else 0x5A / 255.0)
    put('breeze_w_next', visibility='visible' if variant['next'] else 'gone', tint=skip_color)
    put('breeze_w_previous', visibility='visible' if variant['previous'] else 'gone', tint=skip_color)
    if layout == 'PILL':
        return o

    put('breeze_w_like',
        visibility='gone' if not variant['like'] else ('visible' if has_item else 'invisible'),
        src='breeze_w_ic_star' if state.get('liked') else 'breeze_w_ic_star_outline',
        tint=colors['text'])

    if layout in ('WIDE', 'TALL'):
        # WidgetLogic.showsBrand
        brand = bool(art) and (layout == 'TALL' or variant['min_width'] >= 304)
        put('breeze_w_brand', visibility='visible' if brand else 'gone')
        image('breeze_w_brand', colors['textSecondary'])
        # WidgetLogic.timesMode
        speed = state.get('speed', 1.0)
        duration = state.get('durationMs', 0)
        if not variant['times'] or not has_item:
            mode = 'HIDDEN'
        elif state.get('live'):
            mode = 'LIVE'
        elif not state.get('positionKnown', True):
            mode = 'HIDDEN'
        elif not playing:
            mode = 'STILL'
        elif 0.99 < speed < 1.01:
            mode = 'TICKING'
        elif duration > 0:
            mode = 'DURATION_ONLY'
        else:
            mode = 'HIDDEN'
        if mode == 'HIDDEN':
            put('breeze_w_times', visibility='gone')
            return o
        put('breeze_w_times', visibility='visible')
        position = state.get('positionMs', 0)

        def show(view, shown):
            put(view, visibility='visible' if shown else 'gone')

        show('breeze_w_live', mode == 'LIVE')
        show('breeze_w_elapsed', mode == 'TICKING')
        show('breeze_w_elapsed_still', mode == 'STILL')
        put('breeze_w_elapsed', text=elapsed(position))
        put('breeze_w_elapsed_still', text=elapsed(position))
        has_length = duration > 0 and mode != 'LIVE'
        show('breeze_w_duration', has_length)
        put('breeze_w_duration', text=elapsed(duration) if has_length else '')
        bar = mode == 'STILL' and duration > 0
        put('breeze_w_progress', visibility='visible' if bar else 'invisible',
            progress=(position / duration if duration > 0 else 0),
            fill=colors['text'], track=with_alpha(colors['text'], 0x99 / 255.0 * 0.35))
        for view in ('breeze_w_elapsed', 'breeze_w_elapsed_still', 'breeze_w_live', 'breeze_w_duration'):
            text_color(view, colors['textSecondary'])
    return o


# ---------------------------------------------------------- drawables to HTML

def load_xml(folder, name):
    return ET.parse(os.path.join(RES, folder, name + '.xml')).getroot()


def shape_css(root, res, tint):
    """CSS of a <shape>; with a tint, the tint's colour and the shape's alpha
    (PorterDuff SRC_IN, as android:tintMode="src_in")."""
    def paint(value):
        color = res.color(value)
        if tint is None:
            return color
        return (tint[0], tint[1], tint[2], tint[3] * color[3])

    rules = []
    oval = root.get(A + 'shape') == 'oval'
    corners = root.find('corners')
    if oval:
        rules.append('border-radius:50%')
    elif corners is not None:
        rules.append('border-radius:%gpx' % res.dimen(corners.get(A + 'radius')))
    solid = root.find('solid')
    if solid is not None:
        rules.append('background:%s' % css(paint(solid.get(A + 'color'))))
    gradient = root.find('gradient')
    if gradient is not None:
        angle = int(gradient.get(A + 'angle', '0'))
        # Android: 0 is left to right, 90 bottom to top, 270 top to bottom.
        direction = {0: 'to right', 90: 'to top', 180: 'to left', 270: 'to bottom'}[angle % 360]
        stops = [css(paint(gradient.get(A + 'startColor'))) + ' 0%']
        if gradient.get(A + 'centerColor') is not None:
            center = float(gradient.get(A + 'centerY', gradient.get(A + 'centerX', '0.5')))
            stops.append('%s %g%%' % (css(paint(gradient.get(A + 'centerColor'))), center * 100))
        stops.append(css(paint(gradient.get(A + 'endColor'))) + ' 100%')
        rules.append('background:linear-gradient(%s, %s)' % (direction, ', '.join(stops)))
    stroke = root.find('stroke')
    if stroke is not None:
        rules.append('border:%gpx solid %s' % (
            res.dimen(stroke.get(A + 'width')), css(paint(stroke.get(A + 'color')))))
    size = root.find('size')
    intrinsic = None
    if size is not None:
        intrinsic = (res.dimen(size.get(A + 'width')), res.dimen(size.get(A + 'height')))
    return ';'.join(rules), intrinsic


def vector_svg(root, res, tint):
    """Inline SVG of a <vector>, its paints replaced by the tint."""
    width = res.dimen(root.get(A + 'width'))
    height = res.dimen(root.get(A + 'height'))
    view = (root.get(A + 'viewportWidth'), root.get(A + 'viewportHeight'))

    def paint(value):
        color = res.color(value)
        if tint is None:
            return color
        return (tint[0], tint[1], tint[2], tint[3] * color[3])

    def draw(node):
        out = []
        for child in node:
            if child.tag == 'group':
                out.append('<g transform="translate(%s %s)">%s</g>' % (
                    child.get(A + 'translateX', '0'), child.get(A + 'translateY', '0'), draw(child)))
            elif child.tag == 'path':
                attributes = ['d="%s"' % child.get(A + 'pathData')]
                fill = child.get(A + 'fillColor')
                attributes.append('fill="%s"' % (css(paint(fill)) if fill else 'none'))
                stroke = child.get(A + 'strokeColor')
                if stroke:
                    attributes.append('stroke="%s"' % css(paint(stroke)))
                    attributes.append('stroke-width="%s"' % child.get(A + 'strokeWidth', '1'))
                    attributes.append('stroke-linecap="%s"' % child.get(A + 'strokeLineCap', 'butt'))
                    attributes.append('stroke-linejoin="%s"' % child.get(A + 'strokeLineJoin', 'miter'))
                out.append('<path %s/>' % ' '.join(attributes))
        return ''.join(out)

    svg = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s %s" width="100%%" height="100%%" '
           'preserveAspectRatio="xMidYMid meet" style="display:block">%s</svg>' % (view[0], view[1], draw(root)))
    return svg, (width, height)


# -------------------------------------------------------------- views to HTML

class Renderer:
    def __init__(self, res, overrides):
        self.res = res
        self.o = overrides

    def layout(self, name):
        return load_xml('layout', name)

    def size(self, value):
        if value in (None, 'wrap_content'):
            return 'wrap'
        if value in ('match_parent', 'fill_parent'):
            return 'match'
        return self.res.dimen(value)

    def render(self, node, parent, extra=None):
        """HTML of a view; parent is 'frame', 'row', 'column' or 'root'."""
        tag = node.tag
        attrs = dict(node.attrib)
        if tag == 'include':
            included = self.layout(attrs['layout'].split('/')[1])
            overriding = {key: value for key, value in attrs.items() if key.startswith(A + 'layout_')}
            if included.tag == 'merge':
                return ''.join(self.render(child, parent) for child in included)
            return self.render(included, parent, overriding)
        if extra:
            attrs.update(extra)

        def get(name, default=None):
            return attrs.get(A + name, default)

        view = (get('id') or '').replace('@+id/', '').replace('@android:id/', 'android_')
        o = self.o.get(view, {})
        style = ['box-sizing:border-box', 'min-width:0', 'min-height:0']

        visibility = o.get('visibility', get('visibility', 'visible'))
        if visibility == 'gone':
            return ''
        if visibility == 'invisible':
            style.append('visibility:hidden')

        width, height = self.size(get('layout_width')), self.size(get('layout_height'))
        weight = float(get('layout_weight', '0'))
        gravity = get('layout_gravity', '')

        if parent == 'root':
            style += ['width:100%', 'height:100%']
        elif parent == 'frame':
            style.append('grid-area:1/1')
            horizontal = 'stretch' if width == 'match' else 'start'
            vertical = 'stretch' if height == 'match' else 'start'
            for part in gravity.split('|'):
                if part == 'center':
                    horizontal = horizontal if width == 'match' else 'center'
                    vertical = vertical if height == 'match' else 'center'
                elif part == 'center_vertical':
                    vertical = vertical if height == 'match' else 'center'
                elif part == 'center_horizontal':
                    horizontal = horizontal if width == 'match' else 'center'
                elif part == 'bottom':
                    vertical = 'end'
                elif part == 'end':
                    horizontal = 'end'
            style += ['justify-self:%s' % horizontal, 'align-self:%s' % vertical]
            if isinstance(width, float):
                style.append('width:%gpx' % width)
            if isinstance(height, float):
                style.append('height:%gpx' % height)
        else:
            main, cross = (width, height) if parent == 'row' else (height, width)
            main_name, cross_name = ('width', 'height') if parent == 'row' else ('height', 'width')
            if weight > 0:
                style.append('flex:%g 1 0px' % weight)
            elif main == 'match':
                style.append('flex:1 1 auto')
            elif isinstance(main, float):
                style.append('flex:0 0 %gpx' % main)
            else:
                style.append('flex:0 0 auto')
            if cross == 'match':
                style.append('align-self:stretch')
            elif isinstance(cross, float):
                style.append('%s:%gpx' % (cross_name, cross))
            if 'top' in gravity.split('|') and parent == 'row':
                style.append('align-self:flex-start')
            del main_name

        for side, name in (('top', 'Top'), ('bottom', 'Bottom'), ('left', 'Start'), ('right', 'End')):
            margin = get('layout_margin' + name) or get('layout_margin')
            if margin:
                style.append('margin-%s:%gpx' % (side, self.res.dimen(margin)))
            padding = get('padding' + name) or get('padding')
            if padding:
                style.append('padding-%s:%gpx' % (side, self.res.dimen(padding)))

        background = get('background', '')
        clip_radius = None
        if background.startswith('@drawable/'):
            shape = load_xml('drawable', background.split('/')[1])
            corners = shape.find('corners')
            if corners is not None and get('clipToOutline') == 'true':
                clip_radius = self.res.dimen(corners.get(A + 'radius'))
                style += ['border-radius:%gpx' % clip_radius, 'overflow:hidden']

        if tag in ('FrameLayout', 'LinearLayout'):
            inner_gravity = get('gravity', '').split('|')
            if tag == 'FrameLayout':
                style += ['display:grid', 'grid-template:minmax(0,1fr) / minmax(0,1fr)']
                kind = 'frame'
            else:
                row = get('orientation', 'horizontal') == 'horizontal'
                kind = 'row' if row else 'column'
                style += ['display:flex', 'flex-direction:%s' % ('row' if row else 'column')]
                main_center = 'center' in inner_gravity or (
                    'center_horizontal' if row else 'center_vertical') in inner_gravity
                cross_center = 'center' in inner_gravity or (
                    'center_vertical' if row else 'center_horizontal') in inner_gravity
                if main_center:
                    style.append('justify-content:center')
                style.append('align-items:%s' % ('center' if cross_center else 'flex-start'))
            children = ''.join(self.render(child, kind) for child in node)
            return '<div data-id="%s" style="%s">%s</div>' % (view, ';'.join(style), children)

        if tag in ('TextView', 'Chronometer'):
            text = o.get('text', self.res.string(get('text', '')))
            if tag == 'Chronometer' and not text:
                text = '00:00'
            size = self.res.dimen(get('textSize'))
            color = o.get('color') or self.res.color(get('textColor'))
            family = get('fontFamily', 'sans-serif')
            weight_css = 700 if get('textStyle') == 'bold' else (500 if 'medium' in family else 400)
            style += [
                'font-size:%gpx' % size, 'line-height:1.172', 'color:%s' % css(color),
                'font-weight:%d' % weight_css, 'letter-spacing:%sem' % get('letterSpacing', '0'),
                'overflow:hidden', 'text-overflow:ellipsis',
            ]
            if 'tnum' in get('fontFeatureSettings', ''):
                style.append('font-variant-numeric:tabular-nums')
            if get('maxLines', '1') == '1':
                style.append('white-space:nowrap')
            else:
                style += ['display:-webkit-box', '-webkit-box-orient:vertical',
                          '-webkit-line-clamp:%s' % get('maxLines')]
            if 'center_horizontal' in get('gravity', ''):
                style.append('text-align:center')
            if parent == 'column' and width == 'match':
                style.append('align-self:stretch')
            return '<div data-id="%s" style="%s">%s</div>' % (view, ';'.join(style), html.escape(text))

        if tag == 'ProgressBar':
            radius = 2
            fill = o.get('fill') or self.res.color('@color/breeze_w_progress_fill')
            track = o.get('track') or self.res.color('@color/breeze_w_progress_track')
            style += ['background:%s' % css(track), 'border-radius:%dpx' % radius, 'overflow:hidden']
            inner = '<div style="height:100%%;width:%.2f%%;background:%s"></div>' % (
                100 * o.get('progress', 0), css(fill))
            return '<div data-id="%s" style="%s">%s</div>' % (view, ';'.join(style), inner)

        if tag in ('ImageView', 'ImageButton'):
            tint = o.get('tint')
            if tint is None and get('tint'):
                tint = self.res.color(get('tint'))
            scale = get('scaleType', 'fitCenter')
            style += ['display:grid', 'grid-template:minmax(0,1fr) / minmax(0,1fr)']
            content = ''
            bitmap = o.get('bitmap')
            source = o.get('src') or (get('src', '').split('/')[1] if get('src') else None)
            adjust = ''
            if bitmap and get('adjustViewBounds') == 'true' and width == 'wrap':
                # ImageView.onMeasure: as wide as it is tall (square
                # bitmaps), up to maxWidth; the page's script sets it.
                limit = self.res.dimen(get('maxWidth')) if get('maxWidth') else 9999
                adjust = ' data-adjust="%g"' % limit
                style.append('width:0px')
            if bitmap:
                fit = {'centerCrop': 'cover', 'fitXY': 'fill'}.get(scale, 'contain')
                position = 'left top' if scale == 'fitStart' else 'center'
                content = ('<img src="%s" style="grid-area:1/1;width:100%%;height:100%%;'
                           'object-fit:%s;object-position:%s;display:block">' % (bitmap, fit, position))
            elif source:
                drawable = load_xml('drawable', source)
                if drawable.tag == 'vector':
                    svg, intrinsic = vector_svg(drawable, self.res, tint)
                    if width == 'wrap' and parent != 'root':
                        style.append('width:%gpx' % intrinsic[0])
                    if height == 'wrap' and parent != 'root':
                        style.append('height:%gpx' % intrinsic[1])
                    content = '<div style="grid-area:1/1;min-width:0;min-height:0">%s</div>' % svg
                else:
                    shape, intrinsic = shape_css(drawable, self.res, tint)
                    content = '<div style="grid-area:1/1;box-sizing:border-box;%s"></div>' % shape
            return '<div data-id="%s"%s style="%s">%s</div>' % (view, adjust, ';'.join(style), content)

        raise ValueError('a view the mock-up does not know: %s' % tag)


def widget_html(kind, width, height, state, style, night, tables, art_files):
    """One widget of `width` x `height` dp, as the launcher would show it."""
    res = Resources(night)
    variant = pick(tables[kind], width, height)
    overrides = scene(variant, state, style, night, res, art_files)
    renderer = Renderer(res, overrides)
    root = renderer.layout(LAYOUT_FILES[variant['layout']])
    body = renderer.render(root, 'root')
    return ('<div class="host" style="width:%gpx;height:%gpx">%s</div>' % (width, height, body), variant)


# ------------------------------------------------------------------- pictures

def find_flutter():
    root = os.environ.get('FLUTTER_ROOT')
    if not root:
        binary = shutil.which('flutter')
        if binary:
            root = os.path.dirname(os.path.dirname(os.path.realpath(binary)))
    return root


def fonts_css():
    root = find_flutter()
    folder = os.path.join(root or '', 'bin', 'cache', 'artifacts', 'material_fonts')
    faces = []
    for weight, name in ((400, 'Roboto-Regular'), (500, 'Roboto-Medium'), (700, 'Roboto-Bold')):
        path = os.path.join(folder, name + '.ttf')
        if os.path.isfile(path):
            faces.append('@font-face{font-family:Mock;font-weight:%d;src:url("file://%s")}' % (weight, path))
    return '\n'.join(faces)


WALLPAPERS = {
    # A bright day wallpaper and a deep night one, with colour for the glass
    # to catch; then the two worst cases of the contrast rule.
    'jour': ('radial-gradient(circle at 18% 22%, #ffd9a8 0, transparent 42%),'
             'radial-gradient(circle at 82% 30%, #b9e3ff 0, transparent 46%),'
             'radial-gradient(circle at 60% 85%, #ffc4dc 0, transparent 50%),'
             'linear-gradient(160deg, #f6f1ea, #dfe9f5)'),
    'nuit': ('radial-gradient(circle at 20% 25%, #5a2a7a 0, transparent 45%),'
             'radial-gradient(circle at 85% 20%, #123c6e 0, transparent 50%),'
             'radial-gradient(circle at 65% 90%, #7a2440 0, transparent 50%),'
             'linear-gradient(160deg, #0b0c16, #141826)'),
    'blanc': '#ffffff',
    'noir': '#000000',
    'photo': ('repeating-linear-gradient(115deg, rgba(255,255,255,.55) 0 14px, rgba(0,0,0,.45) 14px 30px),'
              'linear-gradient(90deg, #ffe680, #ff6f61 35%, #3a8dde 70%, #1b1b3a)'),
}
NIGHT_WALLPAPERS = {'nuit', 'noir'}

# ImageView's adjustViewBounds: a square bitmap as wide as its view is tall.
ADJUST_JS = ("<script>document.querySelectorAll('[data-adjust]').forEach(function(e){"
             "e.style.width=Math.min(e.parentElement.clientHeight,parseFloat(e.dataset.adjust))+'px';});</script>")

PAGE = '''<!doctype html><html><head><meta charset="utf-8"><style>
%(fonts)s
html,body{margin:0;background:%(page)s}
body{font-family:Mock,Roboto,sans-serif;-webkit-font-smoothing:antialiased}
.screen{display:inline-flex;flex-direction:column;gap:18px;padding:22px;background:%(wallpaper)s}
.row{display:flex;gap:18px;align-items:flex-start;flex-wrap:wrap}
.cell{display:flex;flex-direction:column;gap:6px;align-items:flex-start}
.host{position:relative}
.note{font:500 10px Mock,sans-serif;color:%(ink)s;background:%(label)s;padding:2px 7px;border-radius:8px;
  max-width:360px}
.title{font:700 15px Mock,sans-serif;color:%(ink)s;background:%(label)s;padding:4px 10px;border-radius:10px;
  align-self:flex-start}
</style></head><body><div class="screen" id="screen">%(body)s</div>%(script)s</body></html>'''


def chrome_shot(markup, target, transparent=False):
    """Draws the page and crops it to its content."""
    folder = tempfile.mkdtemp(prefix='breeze-widget-mock-')
    try:
        page = os.path.join(folder, 'page.html')
        with open(page, 'w', encoding='utf-8') as out:
            out.write(markup)
        raw = os.path.join(folder, 'raw.png')
        command = [
            'google-chrome', '--headless=new', '--no-sandbox', '--disable-gpu', '--hide-scrollbars',
            '--disable-background-networking', '--disable-component-update', '--no-first-run',
            '--disable-sync', '--disable-default-apps', '--disable-extensions',
            '--force-device-scale-factor=%d' % SCALE, '--window-size=1500,3400',
            '--allow-file-access-from-files', '--virtual-time-budget=2000',
            '--default-background-color=00000000' if transparent else '--default-background-color=FF00FEFF',
            '--screenshot=' + raw, 'file://' + page,
        ]
        subprocess.run(command, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
        picture = Image.open(raw).convert('RGBA')
        if transparent:
            box = picture.getchannel('A').getbbox()
        else:
            marker = Image.new('RGBA', picture.size, (255, 0, 254, 255))
            box = ImageChops.difference(picture, marker).convert('RGB').getbbox()
        picture = picture.crop(box)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if target.endswith('.webp'):
            picture.save(target, 'WEBP', quality=82, method=6)
        else:
            picture.convert('RGB').save(target, optimize=True)
        return picture.size
    finally:
        shutil.rmtree(folder, ignore_errors=True)


def page(title, rows, wallpaper):
    night = wallpaper in NIGHT_WALLPAPERS
    body = ['<div class="title">%s</div>' % html.escape(title)]
    for row in rows:
        cells = ''.join(
            '<div class="cell">%s<div class="note">%s</div></div>' % (markup, html.escape(note))
            for markup, note in row)
        body.append('<div class="row">%s</div>' % cells)
    return PAGE % {
        'fonts': fonts_css(), 'script': ADJUST_JS, 'page': '#FF00FE', 'wallpaper': WALLPAPERS[wallpaper],
        'ink': '#f2f2f6' if night else '#15161c',
        'label': 'rgba(0,0,0,.45)' if night else 'rgba(255,255,255,.6)',
        'body': ''.join(body),
    }


def make_artworks(folder):
    """Sample artworks (drawn here, no real cover), plain and rounded as
    NowPlayingWidgets.kt rounds the large one (ROUND_LARGE)."""
    samples = {
        'sakura': ((255, 120, 170), (90, 50, 160), (255, 190, 120)),
        'ocean': ((30, 140, 190), (10, 40, 90), (120, 220, 210)),
        'amber': ((240, 160, 40), (120, 50, 10), (255, 220, 150)),
    }
    files = {}
    for name, (first, second, spot) in samples.items():
        side = 300
        picture = Image.new('RGB', (side, side))
        draw = ImageDraw.Draw(picture)
        for y in range(side):
            t = y / (side - 1)
            draw.line([(0, y), (side, y)], fill=tuple(int(first[i] * (1 - t) + second[i] * t) for i in range(3)))
        glow = Image.new('RGB', (side, side), (0, 0, 0))
        ImageDraw.Draw(glow).ellipse([150, 30, 270, 150], fill=spot)
        ImageDraw.Draw(glow).ellipse([40, 170, 130, 260], fill=tuple(c // 2 for c in spot))
        glow = glow.filter(ImageFilter.GaussianBlur(14))
        picture = ImageChops.screen(picture, glow)
        plain = os.path.join(folder, name + '.png')
        picture.save(plain)
        radius = max(4, int(-(-side * 0.085 // 1)))
        mask = Image.new('L', (side * 4, side * 4), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, side * 4 - 1, side * 4 - 1], radius * 4, fill=255)
        rounded = picture.convert('RGBA')
        rounded.putalpha(mask.resize((side, side), Image.LANCZOS))
        large = os.path.join(folder, name + '-large.png')
        rounded.save(large)
        files[name] = {'plain': 'file://' + plain, 'large': 'file://' + large}
    return files


SONGS = {
    'sakura': ('Sakura Night', 'Hikari Ensemble'),
    'ocean': ('Marée basse', 'Les Embruns'),
    'amber': ("L'heure dorée, pt. 2 (version longue)", 'Soleil Couchant & Friends'),
}


def state(kind, art='sakura'):
    title, artist = SONGS[art]
    base = {'hasItem': True, 'title': title, 'artist': artist, 'art': art, 'liked': True,
            'durationMs': 225000, 'positionMs': 42000, 'speed': 1.0}
    if kind == 'playing':
        return dict(base, playing=True)
    if kind == 'paused':
        return dict(base, playing=False, liked=False, positionMs=83000)
    if kind == 'radio':
        return dict(base, playing=True, live=True, title='FIP', artist='Radio France', durationMs=0,
                    liked=False)
    if kind == 'noart':
        return dict(base, playing=False, art=None)
    if kind == 'resume':
        return {'hasItem': False, 'resumable': True}
    return {'hasItem': False}


STATE_NAMES = {'playing': 'en lecture', 'paused': 'en pause', 'radio': 'radio', 'idle': 'rien à lire',
               'resume': 'à reprendre', 'noart': 'sans pochette'}

# Sizes in dp: Android's reference cells (73n - 16 by 118m - 16), and One UI
# on a Fold as measured on similar phones (about 85 x 108dp cells).
COMPACT_SIZES = [(130, 102, '2 × 1'), (165, 100, '2 × 1 One UI'), (203, 102, '3 × 1'),
                 (276, 102, '4 × 1'), (349, 102, '5 × 1')]
PLAYER_SIZES = [(130, 220, '2 × 2'), (203, 220, '3 × 2'), (276, 220, '4 × 2'), (340, 215, '4 × 2 One UI'),
                (276, 102, '4 × 1'), (276, 150, '4 × 1½'), (203, 337, '3 × 3'), (276, 337, '4 × 3'),
                (349, 337, '5 × 3')]
SHORTCUT_SIZES = [(130, 102, '2 × 1'), (215, 105, '2 × 1 Fold ouvert'), (276, 102, '4 × 1'), (340, 100, '4 × 1 One UI'), (269, 51, '4 × 1 couché'),
                  (130, 220, '2 × 2'), (276, 220, '4 × 2')]


def build_all(styles, out):
    tables = read_variants()
    art_folder = tempfile.mkdtemp(prefix='breeze-widget-art-')
    art = make_artworks(art_folder)
    made = []

    def shot(name, title, rows, wallpaper):
        target = os.path.join(out, name + '.png')
        size = chrome_shot(page(title, rows, wallpaper), target)
        made.append((target, size))
        print('%-46s %4d x %-4d' % (os.path.basename(target), size[0], size[1]))

    def cell(kind, size, state_name, style_name, night, art_name='sakura'):
        width, height, label = size
        markup, variant = widget_html(kind, width, height, state(state_name, art_name), styles[style_name],
                                      night, tables, art)
        note = '%s · %d × %d dp · %s · %s' % (label, width, height, variant['layout'].lower(),
                                              STATE_NAMES[state_name])
        return markup, note

    try:
        for wallpaper in ('jour', 'nuit'):
            night = wallpaper in NIGHT_WALLPAPERS
            mode = 'sombre' if night else 'clair'
            # Lecteur compact: every width, playing (tinted) and idle.
            rows = [
                [cell('compact', size, 'playing', 'art_sakura', night) for size in COMPACT_SIZES[:3]],
                [cell('compact', size, 'playing', 'art_sakura', night) for size in COMPACT_SIZES[3:]],
                [cell('compact', COMPACT_SIZES[3], 'paused', 'art_ocean', night, 'ocean'),
                 cell('compact', COMPACT_SIZES[4], 'radio', 'art_amber', night, 'amber')],
                [cell('compact', COMPACT_SIZES[3], 'playing', 'art_amber', night, 'amber'),
                 cell('compact', COMPACT_SIZES[2], 'noart', 'theme_ongaku', night)],
                [cell('compact', size, 'resume', 'theme_ongaku', night) for size in COMPACT_SIZES[:3]],
                [cell('compact', COMPACT_SIZES[3], 'resume', 'theme_ongaku', night),
                 cell('compact', COMPACT_SIZES[4], 'idle', 'theme_ongaku', night)],
            ]
            shot('widgets-compact-%s' % mode, 'Breeze · Lecteur compact — %s (maquette)' % mode, rows, wallpaper)

            # Lecteur: every size, playing.
            rows = [
                [cell('player', size, 'playing', 'art_sakura', night) for size in PLAYER_SIZES[:3]],
                [cell('player', size, 'playing', 'art_sakura', night) for size in PLAYER_SIZES[3:6]],
                [cell('player', size, 'playing', 'art_sakura', night) for size in PLAYER_SIZES[6:]],
            ]
            shot('widgets-lecteur-%s-lecture' % mode, 'Breeze · Lecteur — en lecture, %s (maquette)' % mode,
                 rows, wallpaper)
            # Paused (the bar), a radio, a long title.
            rows = [
                [cell('player', PLAYER_SIZES[2], 'paused', 'art_ocean', night, 'ocean'),
                 cell('player', PLAYER_SIZES[2], 'radio', 'art_amber', night, 'amber'),
                 cell('player', PLAYER_SIZES[0], 'paused', 'art_ocean', night, 'ocean')],
                [cell('player', PLAYER_SIZES[7], 'paused', 'art_ocean', night, 'ocean'),
                 cell('player', PLAYER_SIZES[3], 'playing', 'art_amber', night, 'amber'),
                 cell('player', PLAYER_SIZES[1], 'paused', 'art_amber', night, 'amber')],
            ]
            shot('widgets-lecteur-%s-pause-radio' % mode,
                 'Breeze · Lecteur — pause, radio, titre long, %s (maquette)' % mode, rows, wallpaper)
            # Nothing playing.
            rows = [
                [cell('player', size, 'resume', 'theme_ongaku', night) for size in PLAYER_SIZES[:3]],
                [cell('player', PLAYER_SIZES[4], 'idle', 'theme_ongaku', night),
                 cell('player', PLAYER_SIZES[5], 'idle', 'theme_ongaku', night),
                 cell('player', PLAYER_SIZES[7], 'resume', 'theme_ongaku', night)],
            ]
            shot('widgets-lecteur-%s-repos' % mode, 'Breeze · Lecteur — rien en lecture, %s (maquette)' % mode,
                 rows, wallpaper)

            # Raccourcis.
            rows = [
                [cell('shortcuts', size, 'idle', 'theme_ongaku', night) for size in SHORTCUT_SIZES[:3]],
                [cell('shortcuts', size, 'idle', 'theme_ongaku', night) for size in SHORTCUT_SIZES[3:]],
                [cell('shortcuts', SHORTCUT_SIZES[2], 'playing', 'art_sakura', night),
                 cell('shortcuts', SHORTCUT_SIZES[5], 'playing', 'art_sakura', night)],
            ]
            shot('widgets-raccourcis-%s' % mode, 'Breeze · Raccourcis — %s (maquette)' % mode, rows, wallpaper)

            # The themes, nothing playing.
            themes = [('ongaku', 'Breeze'), ('washi', 'Sunset'), ('sumi', 'Dusk'), ('ai', 'Ocean'),
                      ('matcha', 'Meadow'), ('sakura', 'Blossom'), ('kin', 'Amber'), ('ongaku_oled', 'Noir pur')]
            rows = []
            for index in range(0, len(themes), 2):
                row = []
                for key, label in themes[index:index + 2]:
                    markup, _ = widget_html('compact', 276, 102, state('resume'), styles['theme_' + key],
                                            night, tables, art)
                    row.append((markup, 'thème %s · compact' % label))
                    markup, _ = widget_html('shortcuts', 276, 102, state('idle'), styles['theme_' + key],
                                            night, tables, art)
                    row.append((markup, 'thème %s · raccourcis' % label))
                rows.append(row)
            shot('widgets-themes-%s' % mode, 'Les thèmes, rien en lecture — %s (maquette)' % mode, rows, wallpaper)

        # « Transparence » and the contrast rule, over the worst wallpapers.
        names = ['forte', 'moyenne', 'légère']
        for wallpaper in ('blanc', 'noir', 'photo'):
            for night in (False, True):
                rows = []
                for step in range(3):
                    row = []
                    for style_name, kind_state, art_name in (('art_sakura_t%d' % step, 'playing', 'sakura'),
                                                             ('theme_ongaku_t%d' % step, 'resume', 'sakura')):
                        style = styles[style_name]
                        glass = style['night' if night else 'day']
                        markup, _ = widget_html('compact', 276, 102, state(kind_state, art_name), style, night,
                                                tables, art)
                        row.append((markup, 'transparence %s · opacité %d %%' % (
                            names[step], round(glass['surfaceAlpha'] / 2.55))))
                        markup, _ = widget_html('player', 276, 220, state(kind_state, art_name), style, night,
                                                tables, art)
                        row.append((markup, 'transparence %s' % names[step]))
                    rows.append(row)
                # A light wallpaper under a dark glass and the reverse: the
                # label colours follow the wallpaper, the widgets the mode.
                name = 'widgets-transparence-fond-%s-%s' % (wallpaper, 'sombre' if night else 'clair')
                target = os.path.join(out, name + '.png')
                markup = page('Transparence sur fond %s — widgets en %s (maquette)' % (
                    wallpaper, 'sombre' if night else 'clair'), rows, wallpaper)
                size = chrome_shot(markup, target)
                made.append((target, size))
                print('%-46s %4d x %-4d' % (os.path.basename(target), size[0], size[1]))

        # A Fold's cover screen (narrow) and inner screen, as a home screen.
        for wallpaper in ('jour', 'nuit'):
            night = wallpaper in NIGHT_WALLPAPERS
            mode = 'sombre' if night else 'clair'
            cover = [
                [cell('compact', (340, 100, 'Lecteur compact 4 × 1'), 'playing', 'art_sakura', night)],
                [cell('player', (340, 215, 'Lecteur 4 × 2'), 'playing', 'art_sakura', night)],
                [cell('shortcuts', (340, 100, 'Raccourcis 4 × 1'), 'playing', 'art_sakura', night)],
                [cell('player', (165, 215, 'Lecteur 2 × 2'), 'playing', 'art_sakura', night),
                 cell('shortcuts', (165, 215, 'Raccourcis 2 × 2'), 'playing', 'art_sakura', night)],
            ]
            shot('widgets-fold-ferme-%s' % mode, 'Fold fermé (écran externe, ≈ 372 dp) — %s (maquette)' % mode,
                 cover, wallpaper)
            inner = [
                [cell('player', (440, 330, 'Lecteur 4 × 3'), 'playing', 'art_ocean', night, 'ocean'),
                 cell('player', (215, 330, 'Lecteur 2 × 3'), 'playing', 'art_ocean', night, 'ocean')],
                [cell('compact', (440, 105, 'Lecteur compact 4 × 1'), 'paused', 'art_ocean', night, 'ocean'),
                 cell('shortcuts', (215, 105, 'Raccourcis 2 × 1'), 'paused', 'art_ocean', night, 'ocean')],
                [cell('player', (440, 220, 'Lecteur 4 × 2'), 'paused', 'art_ocean', night, 'ocean'),
                 cell('shortcuts', (215, 220, 'Raccourcis 2 × 2'), 'paused', 'art_ocean', night, 'ocean')],
            ]
            shot('widgets-fold-ouvert-%s' % mode, 'Fold ouvert (écran interne) — %s (maquette)' % mode,
                 inner, wallpaper)
    finally:
        shutil.rmtree(art_folder, ignore_errors=True)
    return made


def build_previews(styles):
    """The previewImage of each widget: the widget alone, by night, playing,
    on a transparent ground."""
    tables = read_variants()
    art_folder = tempfile.mkdtemp(prefix='breeze-widget-art-')
    art = make_artworks(art_folder)
    target_folder = os.path.join(RES, 'drawable-nodpi')
    try:
        for name, kind, width, height in (('compact', 'compact', 276, 80), ('player', 'player', 276, 220),
                                          ('shortcuts', 'shortcuts', 276, 102)):
            markup, _ = widget_html(kind, width, height, state('playing'), styles['art_sakura'], True, tables, art)
            document = ('<!doctype html><html><head><meta charset="utf-8"><style>%s\n'
                        'html,body{margin:0;background:transparent}'
                        'body{font-family:Mock,Roboto,sans-serif;-webkit-font-smoothing:antialiased}'
                        '.host{position:relative}</style></head><body>%s' + ADJUST_JS
                        + '</body></html>') % (fonts_css(), markup)
            target = os.path.join(target_folder, 'breeze_w_preview_%s.webp' % name)
            size = chrome_shot(document, target, transparent=True)
            print('%-34s %4d x %-4d %6d bytes' % (os.path.basename(target), size[0], size[1],
                                                  os.path.getsize(target)))
    finally:
        shutil.rmtree(art_folder, ignore_errors=True)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    styles = json.load(open(sys.argv[1], encoding='utf-8'))
    if sys.argv[2] == '--previews':
        build_previews(styles)
    else:
        build_all(styles, sys.argv[2])


if __name__ == '__main__':
    main()
