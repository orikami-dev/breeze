/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: a few lines of lyrics as an image to share: the artwork,
/// the title and artist, the lines, the artwork's colours and a small
/// Breeze mark. Same look and same path as the player's story image
/// (`lib/ongaku/lecteur/share_card.dart`): drawn off screen on a canvas.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/lecteur/share_card.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';

/// At most this many lines on a card.
const lyricsCardMaxLines = 5;

/// Lines picked for a card: [start] to [end] included, as indexes of the
/// pickable lines ([lyricsCardLines]).
@immutable
class LyricSelection {
  const LyricSelection(this.start, this.end) : assert(start <= end);

  final int start;
  final int end;

  int get count => end - start + 1;
  bool contains(int index) => index >= start && index <= end;

  @override
  bool operator ==(Object other) =>
      other is LyricSelection && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'LyricSelection($start–$end)';
}

/// The selection after a tap on line [index]. Lines picked are always
/// consecutive, [max] at most:
/// - nothing picked: that line;
/// - a line near the selection: it grows up to there, when that fits;
///   otherwise the selection starts again at that line;
/// - the first or last picked line: it is let go;
/// - a line in the middle: the selection stops there;
/// - the only picked line: nothing is picked any more.
LyricSelection? tapLyricLine(
  LyricSelection? current,
  int index, {
  int max = lyricsCardMaxLines,
}) {
  if (index < 0) return current;
  if (current == null) return LyricSelection(index, index);
  if (current.contains(index)) {
    if (current.count == 1) return null;
    if (index == current.start) return LyricSelection(index + 1, current.end);
    if (index == current.end) return LyricSelection(current.start, index - 1);
    return LyricSelection(current.start, index);
  }
  final start = math.min(current.start, index);
  final end = math.max(current.end, index);
  if (end - start + 1 <= max) return LyricSelection(start, end);
  return LyricSelection(index, index);
}

/// The lines a card can show: those with words (pauses left out), each
/// with its index in [lyrics].
List<({int index, String text})> lyricsCardLines(TimedLyrics lyrics) => [
  for (var i = 0; i < lyrics.lines.length; i++)
    if (lyrics.lines[i].text.trim().isNotEmpty)
      (index: i, text: lyrics.lines[i].text.trim()),
];

/// Where line [lyricsIndex] of the lyrics is among the pickable [lines]:
/// itself, or the next one with words; null when there is none.
int? lyricsCardRowOf(List<({int index, String text})> lines, int lyricsIndex) {
  if (lines.isEmpty) return null;
  for (var row = 0; row < lines.length; row++) {
    if (lines[row].index >= lyricsIndex) return row;
  }
  return lines.length - 1;
}

/// The shape of the image.
enum LyricsCardFormat {
  /// 1:1, for a post or a message.
  square(Size(1080, 1080)),

  /// 9:16, for a story.
  story(Size(1080, 1920));

  const LyricsCardFormat(this.size);

  final Size size;
}

/// What the lyrics card shows.
class LyricsCardData {
  const LyricsCardData({
    required this.title,
    required this.artist,
    required this.lines,
    required this.colors,
    required this.footer,
    this.format = LyricsCardFormat.square,
    this.artwork,
    this.logo,
  });

  final String title;
  final String artist;

  /// 1 to [lyricsCardMaxLines] lines (more are left out).
  final List<String> lines;

  /// The artwork's palette, darkest first (`ArtworkPalette.colors`).
  final List<Color> colors;

  /// « En écoute sur Breeze ».
  final String footer;
  final LyricsCardFormat format;
  final ui.Image? artwork;
  final ui.Image? logo;
}

/// Draws the lyrics card. PNG, 1080 px wide.
Future<Uint8List> renderLyricsCard(LyricsCardData data) async {
  final size = data.format.size;
  final recorder = ui.PictureRecorder();
  paintLyricsCard(Canvas(recorder), size, data);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.round(), size.height.round());
  picture.dispose();
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('PNG encoding failed');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// The largest and smallest size of the lyrics on a card, in pixels.
const _maxLyricSize = 84.0;
const _minLyricSize = 38.0;

TextStyle _lyricStyle(double size) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  fontWeight: FontWeight.w800,
  letterSpacing: -size * 0.02,
  height: 1.16,
  color: Colors.white,
);

/// The lines laid out at the largest size that fits [width] × [height].
@visibleForTesting
({double fontSize, double height, List<TextPainter> painters})
fitLyricsCardLines(List<String> lines, double width, double height) {
  var size = _maxLyricSize;
  while (true) {
    final painters = [
      for (final line in lines)
        TextPainter(
          text: TextSpan(text: line, style: _lyricStyle(size)),
          textDirection: TextDirection.ltr,
          // The smallest size cuts what still does not fit.
          maxLines: size <= _minLyricSize ? 4 : null,
          ellipsis: size <= _minLyricSize ? '…' : null,
        )..layout(maxWidth: width),
    ];
    final gap = size * 0.42;
    var total = gap * (painters.length - 1);
    for (final painter in painters) {
      total += painter.height;
    }
    if (total <= height || size <= _minLyricSize) {
      return (fontSize: size, height: total, painters: painters);
    }
    for (final painter in painters) {
      painter.dispose();
    }
    size = math.max(_minLyricSize, size - 4);
  }
}

@visibleForTesting
void paintLyricsCard(Canvas canvas, Size size, LyricsCardData data) {
  final w = size.width, h = size.height;
  final story = data.format == LyricsCardFormat.story;
  final colors = data.colors.length >= 4
      ? data.colors
      : ArtworkPalette.fallback.colors;
  paintShareCardBackdrop(canvas, size, colors);
  // The lyrics are white on the artwork's colours: a light veil of black
  // keeps them readable on a pale artwork.
  canvas.drawRect(
    Offset.zero & size,
    Paint()..color = Colors.black.withValues(alpha: 0.16),
  );

  final margin = story ? 96.0 : 88.0;
  final top = story ? 240.0 : 88.0;
  final artSide = story ? 200.0 : 168.0;
  final footerBottom = story ? 190.0 : 104.0;

  // The song: small artwork, title and artist beside it.
  final art = paintShareCardArtwork(
    canvas,
    Rect.fromLTWH(margin, top, artSide, artSide),
    data.artwork,
    colors,
  );
  final textLeft = art.right + 36;
  final textWidth = w - margin - textLeft;
  final title = TextPainter(
    text: TextSpan(
      text: data.title,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: story ? 50 : 46,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        height: 1.16,
        color: Colors.white,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 2,
    ellipsis: '…',
  )..layout(maxWidth: textWidth);
  final artist = TextPainter(
    text: TextSpan(
      text: data.artist,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: story ? 38 : 34,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: Colors.white.withValues(alpha: 0.74),
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: textWidth);
  final hasArtist = data.artist.trim().isNotEmpty;
  final block = title.height + (hasArtist ? 8 + artist.height : 0);
  var y = art.center.dy - block / 2;
  title.paint(canvas, Offset(textLeft, y));
  y += title.height + 8;
  if (hasArtist) artist.paint(canvas, Offset(textLeft, y));
  title.dispose();
  artist.dispose();

  // The lines, as large as they fit, in the middle of what is left.
  final lines = [
    for (final line in data.lines.take(lyricsCardMaxLines))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  final areaTop = art.bottom + (story ? 96 : 60);
  final areaBottom = h - footerBottom - (story ? 110 : 76);
  if (lines.isNotEmpty && areaBottom > areaTop) {
    final fitted = fitLyricsCardLines(
      lines,
      w - margin * 2,
      areaBottom - areaTop,
    );
    final gap = fitted.fontSize * 0.42;
    // A story keeps the lines high, under the song; a square centres them.
    final free = math.max(0, areaBottom - areaTop - fitted.height);
    var lineTop = areaTop + free * (story ? 0.36 : 0.5);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, areaTop, w, areaBottom));
    for (final painter in fitted.painters) {
      painter
        ..paint(canvas, Offset(margin, lineTop))
        ..dispose();
      lineTop += painter.height + gap;
    }
    canvas.restore();
  }

  paintShareCardFooter(
    canvas,
    size,
    data.footer,
    data.logo,
    bottom: footerBottom,
  );
}
