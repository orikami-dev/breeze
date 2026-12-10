/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:musify/ongaku/explore/explore_models.dart';

/// Breeze 2.3: the pictures of the genre and mood tiles, pure parts: which
/// artwork of a category to show, how long it is kept, when it may be
/// fetched, how many fetches run at once, and the scrim colour that keeps
/// the white title readable.

/// How long a tile keeps its picture before asking again (online).
const tileArtFreshFor = Duration(days: 7);

/// Pictures kept per tile (a 2×2 mosaic needs four).
const tileArtMaxImages = 4;

/// Thumbnails that only say « no picture ».
final _placeholder = RegExp(
  r'no_thumbnail|/img/no|default_avatar|placeholder|/default\.jpg|'
  r'/s\.ytimg\.com/yts/img|/yt3\.ggpht\.com/ytc/AIdro_',
  caseSensitive: false,
);

/// Whether [url] is a real artwork worth showing on a tile.
bool isGoodTileImage(String? url) =>
    url != null && isSafeImageUrl(url) && !_placeholder.hasMatch(url);

/// Up to [count] distinct pictures of a category page: playlists and
/// albums first (their covers are made to be seen), then songs and
/// artists; never an item marked explicit nor a grey placeholder.
List<String> pickTileImages(
  List<ExploreSection> sections, {
  int count = tileArtMaxImages,
}) {
  int rank(ExploreKind kind) => switch (kind) {
    ExploreKind.playlist || ExploreKind.album => 0,
    ExploreKind.song => 1,
    ExploreKind.artist => 2,
  };
  final items = [
    for (final section in sections)
      for (final item in section.items)
        if (!item.explicit && isGoodTileImage(item.image)) item,
  ];
  // Stable: keeps the page's order within a rank.
  final ranked = [
    for (var r = 0; r <= 2; r++)
      for (final item in items)
        if (rank(item.kind) == r) item,
  ];
  final seen = <String>{};
  final out = <String>[];
  for (final item in ranked) {
    final url = item.image!;
    if (!seen.add(_sameArtwork(url))) continue;
    out.add(url);
    if (out.length == count) break;
  }
  return out;
}

/// The same picture in two sizes counts once.
String _sameArtwork(String url) {
  final cut = url.indexOf('=w');
  return cut > 0 ? url.substring(0, cut) : url;
}

/// [url] asked at about [pixels] wide when the host knows how (Google's
/// `=w226-h226` suffix); other URLs are left as they are.
String sizedTileImage(String url, int pixels) {
  final px = pixels.clamp(60, 720);
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.host.endsWith('googleusercontent.com')) return url;
  final match = RegExp(r'=w\d+-h\d+[^/]*$').firstMatch(url);
  if (match == null) return url;
  return '${url.substring(0, match.start)}=w$px-h$px-l90-rj';
}

/// What a tile keeps (Hive `cache`): its pictures and when they were found.
class TileArtEntry {
  const TileArtEntry({required this.images, required this.savedAt});

  final List<String> images;
  final DateTime savedAt;

  /// Old enough to ask again (the pictures still show meanwhile).
  bool isStale(DateTime now, {Duration maxAge = tileArtFreshFor}) {
    final age = now.difference(savedAt);
    return age.isNegative || age >= maxAge;
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'images': images,
    'at': savedAt.toUtc().toIso8601String(),
  };

  static TileArtEntry? fromJson(Object? raw) {
    if (raw is! Map || raw['v'] != 1) return null;
    final images = raw['images'];
    final at = raw['at'];
    if (images is! List || at is! String) return null;
    final date = DateTime.tryParse(at);
    if (date == null) return null;
    return TileArtEntry(
      images: [
        for (final url in images.take(tileArtMaxImages))
          if (url is String && isGoodTileImage(url)) url,
      ],
      savedAt: date.toLocal(),
    );
  }
}

/// Whether tile pictures may be fetched now: online, and not while
/// « Économiser les données » saves data on a metered network.
bool mayFetchTileArt({required bool offline, required bool savingData}) =>
    !offline && !savingData;

/// Whether a tile asks for pictures: nothing kept, or kept pictures stale
/// and fetching allowed. Failures are remembered for the run ([failed]).
bool shouldFetchTileArt({
  required TileArtEntry? kept,
  required DateTime now,
  required bool allowed,
  bool failed = false,
}) => allowed && !failed && (kept == null || kept.isStale(now));

/// Runs at most [max] jobs at once, the others wait in order.
class TileArtLimiter {
  TileArtLimiter([this.max = 3]);

  final int max;
  int _running = 0;
  final _waiting = Queue<Completer<void>>();

  int get running => _running;
  int get waiting => _waiting.length;

  Future<T> run<T>(Future<T> Function() job) async {
    if (_running >= max) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await job();
    } finally {
      if (_waiting.isNotEmpty) {
        // The slot passes straight to the next job.
        _waiting.removeFirst().complete();
      } else {
        _running--;
      }
    }
  }
}

// Contrast (WCAG 2), to keep the white title readable on any picture.

double _luminance(Color color) {
  double lin(double c) =>
      c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * lin(color.r) + 0.7152 * lin(color.g) + 0.0722 * lin(color.b);
}

/// Contrast ratio between [a] and [b] (1 to 21).
double contrastRatio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// [top] at [opacity] over [bottom].
Color blend(Color top, double opacity, Color bottom) => Color.from(
  alpha: 1,
  red: top.r * opacity + bottom.r * (1 - opacity),
  green: top.g * opacity + bottom.g * (1 - opacity),
  blue: top.b * opacity + bottom.b * (1 - opacity),
);

/// Opacity of the scrim behind the title.
const tileScrimOpacity = 0.9;

/// Contrast kept behind the title: 3:1, the WCAG level for large bold text
/// (the title is 17 px extra bold, with a faint shadow).
const tileTitleContrast = 3.0;

/// The tile's colour, darkened just enough that white text on it, laid at
/// [tileScrimOpacity] over a white picture (the worst case), keeps a
/// contrast of [target]; the colour stays recognisable.
Color tileScrimColor(Color color, {double target = tileTitleContrast}) {
  var current = Color.from(
    alpha: 1,
    red: color.r,
    green: color.g,
    blue: color.b,
  );
  const white = Color(0xFFFFFFFF);
  for (var i = 0; i < 60; i++) {
    final over = blend(current, tileScrimOpacity, white);
    if (contrastRatio(white, over) >= target) return current;
    current = Color.from(
      alpha: 1,
      red: current.r * 0.95,
      green: current.g * 0.95,
      blue: current.b * 0.95,
    );
  }
  return current;
}

/// « Parcourir » tiles whose search mostly brings radios: their picture is
/// the logos of the most listened stations of the tag.
const radioArtTags = {'news', 'talk', 'sports'};

/// The playlist search whose covers illustrate a « Parcourir » genre tile.
String searchGenreQuery(String tag) => switch (tag) {
  '80s' => '80s hits',
  '90s' => '90s hits',
  'oldies' => 'oldies hits',
  'chillout' => 'chill out music',
  'world' => 'world music',
  'classical' => 'classical music',
  'hip hop' => 'hip hop hits',
  _ => '$tag music',
};
