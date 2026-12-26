/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: finds the music video of a song (one YouTube search, judged
/// by `clip_match.dart`) and remembers the answer, "no clip" included.
library;

import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/video/clip_match.dart';
import 'package:musify/ongaku/video/clip_streams.dart';
import 'package:musify/services/proxy_manager.dart';

/// Songs longer than this are not searched (mixes, podcasts, concerts).
const clipLongestSong = Duration(minutes: 15);

/// The name a song's clip is remembered under: its id in the library.
String? clipSongKey(MediaItem? item) {
  if (item == null) return null;
  final extras = item.extras ?? const {};
  if (extras['isLive'] == true) return null;
  final id = (extras['ytid'] ?? item.id).toString();
  return id.isEmpty ? null : id;
}

/// [item] as a song to find the clip of, or null when it cannot have one
/// (a radio, a podcast or a mix, a song without a title or an artist).
/// Songs of other sources (`src:` ids) and phone files are looked up by
/// title and artist like the others.
ClipSong? clipSongOf(MediaItem? item) {
  if (clipSongKey(item) == null) return null;
  final extras = item!.extras ?? const {};
  final title = (extras['ondeaRawTitle'] ?? item.title).toString().trim();
  final artist = (extras['ondeaRawArtist'] ?? item.artist ?? '')
      .toString()
      .trim();
  if (title.isEmpty || artist.isEmpty) return null;
  final length = item.duration;
  if (length != null && length > clipLongestSong) return null;
  return ClipSong(
    title: title,
    artist: artist,
    durationSeconds: length?.inSeconds,
    ownVideoId: clipVideoIdOf(item),
  );
}

/// Where the answers are kept.
abstract class ClipStore {
  Future<Object?> read(String key);
  Future<void> write(String key, Object value);
}

/// A Hive box of its own (not in backups: it is only a cache).
class HiveClipStore implements ClipStore {
  static const boxName = 'ondeaClips';
  static const _most = 3000;

  Future<Box?> _box() async {
    try {
      return Hive.isBoxOpen(boxName)
          ? Hive.box(boxName)
          : await Hive.openBox(boxName);
    } catch (e) {
      logger.log('Breeze clip: cache not opened', error: e);
      return null;
    }
  }

  @override
  Future<Object?> read(String key) async => (await _box())?.get(key);

  @override
  Future<void> write(String key, Object value) async {
    final box = await _box();
    if (box == null) return;
    if (box.length >= _most) {
      // The oldest fifth goes.
      final byAge = box.keys.toList()
        ..sort((a, b) => _age(box.get(a)).compareTo(_age(box.get(b))));
      await box.deleteAll(byAge.take(_most ~/ 5));
    }
    await box.put(key, value);
  }

  static int _age(Object? entry) =>
      entry is Map && entry['t'] is int ? entry['t'] as int : 0;
}

/// Finds and remembers the clip of each song.
class OndeaClipResolver {
  OndeaClipResolver({
    required this.search,
    required this.lookup,
    required this.gapsOf,
    required this.store,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  /// The one the app uses; tests put their own.
  static OndeaClipResolver instance = OndeaClipResolver(
    search: _youtubeSearch,
    lookup: _youtubeLookup,
    gapsOf: fetchClipGaps,
    store: HiveClipStore(),
  );

  /// YouTube's video search for a query.
  final Future<List<ClipCandidate>> Function(String query) search;

  /// One video by id, or null.
  final Future<ClipCandidate?> Function(String id) lookup;

  /// The non-music parts of a video (SponsorBlock).
  final Future<List<ClipGap>> Function(String id) gapsOf;

  final ClipStore store;
  final DateTime Function() now;

  /// Ticks each time an answer arrives.
  final changes = ValueNotifier<int>(0);

  final _known = <String, ClipMatch>{};
  final _pending = <String, Future<ClipMatch?>>{};
  final _failedAt = <String, DateTime>{};

  /// The answer already in memory for the song [key], or null.
  ClipMatch? known(String? key) => key == null ? null : _known[key];

  /// The clip of [song] (kept under [key]): from memory, from the store,
  /// or searched when [maySearch]. Null when it is not known (no network,
  /// search not allowed); a [ClipMatch] without a video when the song has
  /// no clip.
  ///
  /// Breeze 3.3: with [anyCut], a clip watched with its own sound (Cirrus,
  /// on a TV): one that cannot follow the song's clock will do too
  /// ([ClipMatch.inStep] false). Those answers are kept apart, and a search
  /// that failed is made again at once: somebody pressed the button.
  Future<ClipMatch?> resolve(
    String key,
    ClipSong song, {
    bool maySearch = true,
    bool anyCut = false,
  }) {
    if (anyCut) key = 'any:$key';
    final known = _known[key];
    if (known != null) return Future.value(known);
    return _pending[key] ??= _resolve(key, song, maySearch, anyCut)
        .whenComplete(() {
          // A block: returning the removed future would wait on itself.
          _pending.remove(key);
        });
  }

  Future<ClipMatch?> _resolve(
    String key,
    ClipSong song,
    bool maySearch,
    bool anyCut,
  ) async {
    try {
      final stored = decodeClipMatch(await store.read(key), now());
      if (stored != null) return _remember(key, stored);
      if (!maySearch) return null;
      final failed = _failedAt[key];
      if (!anyCut &&
          failed != null &&
          now().difference(failed) < const Duration(minutes: 5)) {
        return null;
      }
      final match = await findClip(song, anyCut: anyCut);
      await store.write(key, encodeClipMatch(match, now()));
      return _remember(key, match);
    } catch (e) {
      // Not remembered: the network may be back for the next try.
      logger.log('Breeze clip: search failed', error: e);
      _failedAt[key] = now();
      return null;
    }
  }

  ClipMatch _remember(String key, ClipMatch match) {
    if (_known.length > 400) _known.remove(_known.keys.first);
    _known[key] = match;
    changes.value++;
    return match;
  }

  /// Searches the clip of [song]. Throws when the network fails.
  Future<ClipMatch> findClip(ClipSong song, {bool anyCut = false}) async {
    final query = clipSearchQuery(song);
    if (query.isEmpty) return const ClipMatch.none();
    final candidates = [...await search(query)];
    var ranked = rankClipCandidates(song, candidates);
    final own = song.ownVideoId;
    if (ranked.isEmpty && own != null && !candidates.any((c) => c.id == own)) {
      // The song's own video was not in the results: is it the clip?
      final video = await lookup(own);
      if (video != null) ranked = rankClipCandidates(song, [video]);
    }
    for (final candidate in ranked.take(3)) {
      if (candidate.id == own) return ClipMatch(videoId: candidate.id);
      final songSeconds = song.durationSeconds ?? 0;
      final clipSeconds = candidate.durationSeconds ?? 0;
      var timeline = clipTimelineFor(
        songSeconds: songSeconds,
        clipSeconds: clipSeconds,
      );
      timeline ??= clipTimelineFor(
        songSeconds: songSeconds,
        clipSeconds: clipSeconds,
        gaps: await gapsOf(candidate.id),
      );
      if (timeline != null) {
        return ClipMatch(videoId: candidate.id, gaps: timeline.gaps);
      }
    }
    if (anyCut && ranked.isNotEmpty) {
      return ClipMatch(videoId: ranked.first.id, inStep: false);
    }
    return const ClipMatch.none();
  }
}

/// Whether a search may be made now: not with the data saver on mobile
/// data (a search page weighs several hundred kB).
bool get clipSearchAllowed => !(ondeaDataSaver.value && ondeaOnMeteredNetwork);

const _searchTimeout = Duration(seconds: 12);

Future<List<ClipCandidate>> _youtubeSearch(String query) async {
  final results = await ytClient.search.search(query).timeout(_searchTimeout);
  return [
    for (final video in results.take(20))
      ClipCandidate(
        id: video.id.value,
        title: video.title,
        author: video.author,
        durationSeconds: video.duration?.inSeconds,
        isLive: video.isLive,
        views: video.engagement.viewCount,
      ),
  ];
}

Future<ClipCandidate?> _youtubeLookup(String id) async {
  final video = await ytClient.videos.get(id).timeout(_searchTimeout);
  return ClipCandidate(
    id: video.id.value,
    title: video.title,
    author: video.author,
    durationSeconds: video.duration?.inSeconds,
    isLive: video.isLive,
    views: video.engagement.viewCount,
  );
}

/// The non-music parts of the video [id], from SponsorBlock (the service
/// the app already asks for the parts to skip). Throws when it fails.
Future<List<ClipGap>> fetchClipGaps(String id) async {
  final response = await ProxyManager().getProxiedResponse(
    Uri(
      scheme: 'https',
      host: 'sponsor.ajay.app',
      path: '/api/skipSegments',
      queryParameters: {
        'videoID': id,
        'category': [
          'sponsor',
          'selfpromo',
          'interaction',
          'intro',
          'outro',
          'music_offtopic',
        ],
        'actionType': 'skip',
      },
    ),
  );
  // 404: no parts known for this video.
  if (response.statusCode == 404) return const [];
  if (response.statusCode != 200) {
    throw StateError('SponsorBlock answered ${response.statusCode}');
  }
  if (response.bodyBytes.length > 256 * 1024) {
    throw StateError('SponsorBlock answer too large');
  }
  return parseClipGaps(jsonDecode(utf8.decode(response.bodyBytes)));
}

/// Reads SponsorBlock's answer: anything malformed is left out.
@visibleForTesting
List<ClipGap> parseClipGaps(Object? decoded) {
  if (decoded is! List) return const [];
  final gaps = <ClipGap>[];
  for (final entry in decoded.take(100)) {
    if (entry is! Map) continue;
    final segment = entry['segment'];
    if (segment is! List || segment.length != 2) continue;
    final start = segment[0], end = segment[1];
    if (start is! num || end is! num) continue;
    if (!start.isFinite || !end.isFinite || start < 0 || end <= start) {
      continue;
    }
    gaps.add((start: start.toDouble(), end: end.toDouble()));
  }
  return gaps;
}
