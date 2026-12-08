/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/search/search_text.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// A station's name reduced to what tells it apart: no accents, case,
/// punctuation, nor words every station has ("radio", "FM", "live").
String stationKey(String name) {
  final words = foldForSearch(name)
      .replaceAll(RegExp('[^a-z0-9 ]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !_common.contains(w))
      .toList();
  return words.join();
}

const _common = {
  'radio',
  'fm',
  'am',
  'live',
  'direct',
  'officiel',
  'official',
  'tv',
  'la',
  'le',
  'the',
  'en',
  'stream',
  'webradio',
};

/// Whether a YouTube channel is the station's own: same name once both
/// are reduced, or one holds the other and covers most of it. Better no
/// video than another station's.
bool channelMatchesStation(String channel, String station) {
  final a = stationKey(channel), b = stationKey(station);
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  final (short, long) = a.length <= b.length ? (a, b) : (b, a);
  return short.length >= 3 &&
      long.contains(short) &&
      short.length / long.length >= 0.6;
}

final _found = <String, String?>{};
final _missedAt = <String, DateTime>{};

/// The video id of the station's live on its own YouTube channel, or null.
/// Remembered for the session (a miss for 30 minutes).
Future<String?> findStationLive(String station) async {
  final key = stationKey(station);
  if (key.isEmpty || offlineMode.value) return null;
  if (_found[key] != null) return _found[key];
  final missed = _missedAt[key];
  if (missed != null &&
      DateTime.now().difference(missed) < const Duration(minutes: 30)) {
    return null;
  }
  try {
    for (final query in ['$station live', '$station direct']) {
      final results = await ytClient.search
          .search(query, filter: FeatureFilters.live)
          .timeout(const Duration(seconds: 8));
      for (final video in results.take(12)) {
        if (video.isLive && channelMatchesStation(video.author, station)) {
          return _found[key] = video.id.value;
        }
      }
    }
  } catch (e) {
    logger.log('Lumora radio: live video lookup failed', error: e);
    return null; // A failure is not a miss: try again next time.
  }
  _missedAt[key] = DateTime.now();
  return null;
}

/// The live's HLS address, read when the video opens.
Future<Uri> stationLiveUrl(String videoId) async => Uri.parse(
  await ytClient.videos.streams.getHttpLiveStreamUrl(VideoId(videoId)),
);
