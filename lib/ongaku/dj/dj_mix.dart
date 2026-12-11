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
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/dj/beat_analysis.dart';
import 'package:musify/ongaku/dj/dj_engine.dart';
import 'package:musify/ongaku/dj/dj_plan.dart';
import 'package:musify/ongaku/dj/dj_store.dart';
import 'package:musify/ongaku/sound/music_bounds.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaShouldPreload;

/// Breeze 3.0 « Mix DJ »: the mode of « Enchaînement » that mixes songs
/// like a DJ. The crossfade (`lib/ongaku/sound/crossfade.dart`) asks it,
/// a minute and a half before a song ends, to measure the end of that song
/// and the start of the next one; when both have a clear beat and close
/// tempos, the transition is beat-matched ([DjMixRun]); otherwise the
/// usual smart crossfade runs.

/// A song as the mix needs it (from Musify's media item).
class DjSongRef {
  const DjSongRef({
    required this.id,
    required this.title,
    this.album = '',
    this.artist = '',
    this.length,
    this.isLive = false,
  });

  /// From Musify's song map (the queue).
  factory DjSongRef.fromSong(Map song) {
    final seconds = song['duration'];
    return DjSongRef(
      id: song['ytid']?.toString() ?? '',
      title: song['title']?.toString() ?? '',
      album: song['album']?.toString() ?? '',
      artist: song['artist']?.toString() ?? '',
      length: seconds is num && seconds > 0
          ? Duration(seconds: seconds.round())
          : null,
      isLive: song['isLive'] == true,
    );
  }

  final String id;
  final String title;
  final String album;
  final String artist;
  final Duration? length;
  final bool isLive;

  bool get excluded =>
      id.isEmpty ||
      djExcluded(
        id: id,
        title: title,
        album: album,
        artist: artist,
        length: length,
        isLive: isLive,
      );
}

/// Where a song plays from: a file path or a URL, with its headers.
typedef DjSource = (String, Map<String, String>?);

class OndeaDjMix {
  OndeaDjMix._();

  /// « Mix DJ » chosen in « Enchaînement ».
  static bool get on => crossfadeMode.value == CrossfadeMode.dj;

  /// Pairs (`out>in`, song ids) that will be beat-matched: the queue shows
  /// a « Mix DJ » badge between them.
  static final matched = ValueNotifier<Set<String>>(const {});

  static String pairKey(String outId, String inId) => '$outId>$inId';

  /// Measures the start or end of a song: the native decoder by default,
  /// a fake in tests.
  @visibleForTesting
  static Future<BeatEnvelope?> Function(DjSource source, {required bool tail})
  fetchEnvelope = _nativeEnvelope;

  /// Runs the beat analysis: in a background isolate by default.
  @visibleForTesting
  static Future<Map<String, num>?> Function(Map<String, Object?> message)
  analyse = (message) => compute(analyseBeatsMessage, message);

  static final _measures = <String, DjMeasure?>{};
  static final _running = <String, Future<DjMeasure?>>{};
  static final _decisions = <String, DjDecision>{};

  /// Measures that failed (no network...), not tried again for a minute.
  static final _failed = <String, DateTime>{};

  /// The measure of the start or end of [id], from memory or Hive.
  static DjMeasure? measured(String id, BeatEdge edge) {
    final key = djStoreKey(id, edge);
    if (_measures.containsKey(key)) return _measures[key];
    final stored = djStored(id, edge);
    if (stored != null) _remember(key, stored);
    return stored;
  }

  static void _remember(String key, DjMeasure? measure) {
    if (_measures.length >= 64) _measures.remove(_measures.keys.first);
    _measures[key] = measure;
  }

  /// Where the music of [id] ends / starts, when measured (the smart
  /// crossfade uses it too, so the song is not measured twice).
  static MusicBounds? tailBounds(String id) =>
      measured(id, BeatEdge.tail)?.bounds;
  static MusicBounds? headBounds(String id) =>
      measured(id, BeatEdge.head)?.bounds;

  /// Measures, once, the end of [current] and the start of [next], then
  /// decides. Nothing for radios, podcasts, live recordings...
  static Future<DjDecision?> prepare({
    required DjSongRef current,
    required DjSongRef next,
    required Duration currentLength,
    required Future<DjSource?> Function() tailSource,
    required Future<DjSource?> Function() headSource,
  }) async {
    final key = pairKey(current.id, next.id);
    final known = _decisions[key];
    if (known != null) return known;
    if (current.excluded || next.excluded) {
      return _decide(key, const DjDecision.refuse(DjRefusal.excluded));
    }
    final results = await Future.wait([
      _measure(current.id, BeatEdge.tail, currentLength, tailSource),
      _measure(
        next.id,
        BeatEdge.head,
        next.length ?? const Duration(minutes: 3),
        headSource,
      ),
    ]);
    final tail = results[0];
    final head = results[1];
    if (tail == null || head == null) {
      // Not measured (no network, data saver...): try again next time.
      return const DjDecision.refuse(DjRefusal.unknown);
    }
    return _decide(key, decide(current, next, currentLength, tail, head));
  }

  /// The decision from two measures.
  static DjDecision decide(
    DjSongRef current,
    DjSongRef next,
    Duration currentLength,
    DjMeasure tail,
    DjMeasure head,
  ) {
    if (current.excluded || next.excluded) {
      return const DjDecision.refuse(DjRefusal.excluded);
    }
    return planDjTransition(
      DjSong(
        length: currentLength,
        grid: tail.grid,
        musicEnd: tail.bounds?.end,
        fadeOutFrom: tail.bounds?.fadeOutFrom,
      ),
      DjSong(
        length: next.length ?? const Duration(minutes: 3),
        grid: head.grid,
        musicStart: head.bounds?.start,
      ),
    );
  }

  static DjDecision _decide(String key, DjDecision decision) {
    if (_decisions.length >= 64) _decisions.remove(_decisions.keys.first);
    _decisions[key] = decision;
    final transition = decision.transition;
    logger.log(
      transition != null
          ? 'Breeze DJ: beat-matched, rate ${transition.rate.toStringAsFixed(3)}'
                ', ${transition.beats} beats'
          : 'Breeze DJ: plain crossfade (${decision.refusal?.name})',
    );
    final set = {...matched.value};
    if (decision.mixes) {
      set.add(key);
    } else {
      set.remove(key);
    }
    if (set.length > 32) set.remove(set.first);
    if (!setEquals(set, matched.value)) matched.value = set;
    return decision;
  }

  /// Whether the badge goes between [out] and [into] (queue song maps):
  /// decided already, or both measured before (no network here).
  static bool willMix(Map out, Map into) {
    if (!on) return false;
    final a = DjSongRef.fromSong(out);
    final b = DjSongRef.fromSong(into);
    if (a.id.isEmpty || b.id.isEmpty) return false;
    final key = pairKey(a.id, b.id);
    final known = _decisions[key];
    if (known != null) return known.mixes;
    final length = a.length;
    final tail = measured(a.id, BeatEdge.tail);
    final head = measured(b.id, BeatEdge.head);
    if (tail == null || head == null || length == null) return false;
    return decide(a, b, length, tail, head).mixes;
  }

  /// The beat-matched transition decided for these two songs, if any.
  static DjTransition? transitionFor(String outId, String inId) =>
      on ? _decisions[pairKey(outId, inId)]?.transition : null;

  static Future<DjMeasure?> _measure(
    String id,
    BeatEdge edge,
    Duration length,
    Future<DjSource?> Function() source,
  ) {
    final key = djStoreKey(id, edge);
    final known = measured(id, edge);
    if (known != null) return Future.value(known);
    final failed = _failed[key];
    if (failed != null &&
        DateTime.now().difference(failed) < const Duration(minutes: 1)) {
      return Future.value();
    }
    return _running[key] ??= _measureNow(id, edge, length, source).whenComplete(
      () {
        // A block: the removed future, returned by an arrow, would be
        // awaited by whenComplete (itself).
        _running.remove(key);
      },
    );
  }

  static Future<DjMeasure?> _measureNow(
    String id,
    BeatEdge edge,
    Duration length,
    Future<DjSource?> Function() source,
  ) async {
    final key = djStoreKey(id, edge);
    void failed() {
      if (_failed.length >= 64) _failed.remove(_failed.keys.first);
      _failed[key] = DateTime.now();
    }

    try {
      final found = await source();
      if (found == null) {
        failed();
        return null;
      }
      final remote = found.$1.startsWith('http');
      // Data saver on mobile data: no extra download for the mix.
      if (remote && !ondeaShouldPreload()) {
        failed();
        return null;
      }
      final tail = edge == BeatEdge.tail;
      final envelope = await fetchEnvelope(found, tail: tail);
      if (envelope == null) {
        failed();
        return null;
      }
      final grid = BeatGrid.fromMap(
        await analyse({'envelope': envelope.toMap(), 'tail': tail}),
      );
      final coarse = djCoarseEnvelope(envelope);
      final measure = DjMeasure(
        grid: grid,
        bounds: coarse == null
            ? null
            : MusicBounds.measure(
                head: tail ? null : coarse,
                tail: tail ? coarse : null,
                length: length,
              ),
      );
      _remember(key, measure);
      await djStore(id, edge, measure);
      return measure;
    } catch (e) {
      logger.log('Breeze DJ: measure failed', error: e);
      failed();
      return null;
    }
  }

  /// Runs a beat-matched transition on the crossfade's two players. False
  /// when the next song was not ready in time (the usual crossfade then
  /// takes over); true when the transition is over.
  static Future<bool> mix({
    required DjDeck out,
    required DjDeck into,
    required DjTransition plan,
    required double volume,
    required double speed,
    required bool Function() cancelled,
    void Function(double progress)? onProgress,
  }) async {
    final run = DjMixRun(
      out: out,
      into: into,
      plan: plan,
      volume: volume,
      speed: speed,
      cancelled: cancelled,
      onProgress: onProgress,
    );
    final outcome = await run.run();
    logger.log(
      'Breeze DJ: ${outcome.name}, ${run.seeks} seek(s), '
      'worst gap ${run.worstLockedError.round()} ms',
    );
    return outcome != DjOutcome.notReady;
  }

  /// Forgets the decisions and what is held in memory (Hive keeps the
  /// measures).
  static void reset() {
    _decisions.clear();
    _measures.clear();
    _failed.clear();
    matched.value = const {};
  }

  static const _channel = MethodChannel('ondea_player');

  static Future<BeatEnvelope?> _nativeEnvelope(
    DjSource source, {
    required bool tail,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final uri = Uri.tryParse(source.$1);
    // Files and HTTPS only.
    if (uri == null ||
        !(uri.scheme == 'https' || uri.scheme == 'file' || uri.scheme == '')) {
      return null;
    }
    try {
      final map = await _channel
          .invokeMethod<Object?>('audioEnvelope', {
            'source': source.$1,
            'headers': source.$2 ?? const <String, String>{},
            'tail': tail,
            'spanMs': 30000,
            'windowMs': 10,
            'lowHz': 150,
          })
          .timeout(const Duration(seconds: 25), onTimeout: () => null);
      return BeatEnvelope.fromMap(map);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// The 10 ms levels of [envelope] as 50 ms ones (mean power), for the
/// smart crossfade's music bounds.
AudioEnvelope? djCoarseEnvelope(BeatEnvelope envelope) {
  final per = math.max(1, 50 ~/ envelope.windowMs);
  final levels = <double>[];
  for (var i = 0; i + per <= envelope.levels.length; i += per) {
    var power = 0.0;
    for (var j = i; j < i + per; j++) {
      power += math.pow(10, envelope.levels[j] / 10);
    }
    levels.add(
      (10 * math.log(power / per + 1e-12) / math.ln10).clamp(-120.0, 6.0),
    );
  }
  if (levels.isEmpty) return null;
  return AudioEnvelope(
    start: Duration(milliseconds: envelope.startMs),
    window: Duration(milliseconds: envelope.windowMs * per),
    levels: levels,
  );
}
