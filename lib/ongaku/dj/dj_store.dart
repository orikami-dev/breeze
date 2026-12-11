/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/dj/beat_analysis.dart';
import 'package:musify/ongaku/sound/music_bounds.dart';

/// Breeze 3.0 « Mix DJ »: what was measured on the start or the end of a
/// song, kept in Hive's `cache` box so a song is measured once (no data,
/// no battery the next times). Each entry has its `_date` companion, as
/// Musify's cache cleaning expects (entries over 30 days are dropped).
class DjMeasure {
  const DjMeasure({this.grid, this.bounds});

  static DjMeasure? fromMap(Object? map) {
    if (map is! Map || map['v'] != _version) return null;
    Duration? ms(Object? v) => v is int && v >= 0 && v < 24 * 3600 * 1000
        ? Duration(milliseconds: v)
        : null;
    return DjMeasure(
      grid: BeatGrid.fromMap(map['grid']),
      bounds: MusicBounds(
        start: ms(map['start']),
        end: ms(map['end']),
        fadeOutFrom: ms(map['fade']),
      ),
    );
  }

  /// The beats, null when there is no clear beat.
  final BeatGrid? grid;

  /// Where the music starts or ends (for the smart crossfade too).
  final MusicBounds? bounds;

  Map<String, Object?> toMap() => {
    'v': _version,
    'grid': grid?.toMap(),
    'start': bounds?.start?.inMilliseconds,
    'end': bounds?.end?.inMilliseconds,
    'fade': bounds?.fadeOutFrom?.inMilliseconds,
  };
}

const _version = 1;

String djStoreKey(String songId, BeatEdge edge) =>
    'breezeDj$_version:${edge == BeatEdge.head ? 'h' : 't'}:$songId';

/// The measure kept for [songId], if any.
DjMeasure? djStored(String songId, BeatEdge edge) {
  try {
    if (!Hive.isBoxOpen('cache')) return null;
    return DjMeasure.fromMap(Hive.box('cache').get(djStoreKey(songId, edge)));
  } catch (_) {
    return null;
  }
}

/// Keeps [measure] for [songId].
Future<void> djStore(String songId, BeatEdge edge, DjMeasure measure) async {
  try {
    if (!Hive.isBoxOpen('cache')) return;
    final box = Hive.box('cache');
    final key = djStoreKey(songId, edge);
    await box.put(key, measure.toMap());
    await box.put('${key}_date', DateTime.now().toIso8601String());
  } catch (_) {}
}
