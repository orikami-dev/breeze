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

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/lecteur/playback_device.dart';
import 'package:musify/ongaku/lecteur/youtube_calm.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show RequestLimitExceededException, Video;

/// Breeze 3.3: the one door to YouTube's « related videos » (the mixes,
/// the discoveries and « Parce que vous avez écouté » of Accueil, the next
/// song of an endless queue, « Créer un mix »).
///
/// Accueil asks for about thirty songs at once. Each one used to download
/// and read a whole watch page on the app's main thread: on a TV that held
/// the screen for half a minute at every opening, nothing arrived in time,
/// so nothing was kept and the next opening did it all again. Now:
///
/// * a light request, read in another isolate (`VideoClient.getRelated`);
/// * a few at a time ([atOnce]), the others wait their turn, and the time
///   given to a request starts with it, not with its wait;
/// * a song asked twice (two mixes, two pages) is asked once and kept for
///   [keptFor];
/// * when YouTube limits the requests, Accueil's stop for a while
///   ([BreezeYoutubeCalm]).
abstract final class BreezeRelated {
  /// Requests running side by side.
  static int get atOnce => BreezePlaybackDevice.slow ? 2 : 5;

  /// Time given to one request, once it runs.
  static const timeout = Duration(seconds: 10);

  static const keptFor = Duration(minutes: 30);
  static const _keptCount = 80;

  /// YouTube, or a fake in tests.
  @visibleForTesting
  static Future<List<Video>> Function(String id) fetch = _fetch;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static Future<List<Video>> _fetch(String id) =>
      ytClient.videos.getRelated(id);

  static final _kept = <String, ({DateTime at, List<Video> videos})>{};
  static final _asked = <String, Future<List<Video>>>{};
  static final _waiting = Queue<Completer<void>>();
  static int _running = 0;

  /// The videos YouTube suggests after the video [id], best first.
  /// [first]: someone is waiting for it (the next song, a mix being made):
  /// before Accueil's own requests.
  static Future<List<Video>> of(String id, {bool first = false}) {
    final kept = _kept[id];
    if (kept != null && clock().difference(kept.at) < keptFor) {
      return Future.value(kept.videos);
    }
    return _asked[id] ??= _ask(id, first).whenComplete(() {
      // A block: whenComplete waits for a future it is given back, and
      // remove() returns this very one.
      _asked.remove(id);
    });
  }

  static Future<List<Video>> _ask(String id, bool first) async {
    if (_running >= atOnce) {
      final turn = Completer<void>();
      first ? _waiting.addFirst(turn) : _waiting.addLast(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      if (!first && BreezeYoutubeCalm.on) {
        throw RequestLimitExceededException('Paused: YouTube limits requests');
      }
      final videos = await fetch(id).timeout(timeout);
      if (videos.isNotEmpty) {
        _kept.remove(id);
        if (_kept.length >= _keptCount) _kept.remove(_kept.keys.first);
        _kept[id] = (at: clock(), videos: videos);
      }
      return videos;
    } on RequestLimitExceededException {
      if (!BreezeYoutubeCalm.on) BreezeYoutubeCalm.refused();
      rethrow;
    } finally {
      // The next one takes this one's place.
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  @visibleForTesting
  static void reset() {
    fetch = _fetch;
    clock = DateTime.now;
    _kept.clear();
    _asked.clear();
  }
}
