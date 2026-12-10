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

import 'package:flutter/foundation.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/daily_mix.dart';
import 'package:musify/ongaku/decouverte/decouverte_store.dart';
import 'package:musify/ongaku/home/home_feed.dart'
    show HomeFeedCache, cleanSong, ondeaHomeFeedSource;
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/storage/storage_settings.dart' show ondeaNetwork;
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs, userRecentlyPlayed;
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:ondea_storage/ondea_storage.dart' show NetworkKind;

/// What the day's mix is made from (the library and the listening).
class DailyMixInputs {
  const DailyMixInputs({
    this.liked = const [],
    this.topSongs = const [],
    this.recent = const [],
    this.downloads = const [],
    this.profile,
  });

  final List liked;
  final List topSongs;
  final List recent;
  final List downloads;
  final TasteProfile? profile;
}

/// The network part: songs close to [seeds] (Musify's recommendations of
/// the favourite artists' songs). Replaced in tests.
typedef DailyMixDiscover = Future<List<Map>> Function(
  String key,
  List<Map> seeds,
);

/// One request at most this long.
const dailyMixRequestTimeout = Duration(seconds: 20);

/// Breeze 2.3 « Mix du jour »: made at the first opening of the day,
/// kept (works offline afterwards), the same all day. Offline with no mix
/// of the day kept: made from the downloads only, and not kept, so it is
/// made again online.
abstract final class BreezeDailyMix {
  static const _key = 'dailyMix';

  // Replaced in tests.
  static DecouverteStore store = HiveDecouverteStore.instance;
  static DateTime Function() clock = DateTime.now;
  static DailyMixInputs Function() inputs = _inputs;
  static DailyMixDiscover discover = _discover;
  static bool Function() online = _online;

  /// The kept mix changed (the Home tile listens).
  static final changes = ValueNotifier<int>(0);

  static Future<DailyMix>? _making;

  static bool _online() =>
      !offlineMode.value && ondeaNetwork.value?.kind != NetworkKind.none;

  static DailyMixInputs _inputs() {
    final now = DateTime.now();
    var top = <Map>[];
    try {
      top = [
        ...listeningStatsService.monthTopSongs(
          listeningStatsMonthKey(now),
          limit: 50,
        ),
        ...listeningStatsService.yearTopSongs(limit: 50),
      ];
    } catch (_) {}
    TasteProfile? profile;
    try {
      profile = OndeaReco.profile();
    } catch (_) {}
    return DailyMixInputs(
      liked: userLikedSongsList.value,
      topSongs: top,
      recent: userRecentlyPlayed.value,
      downloads: userOfflineSongs.value,
      profile: profile,
    );
  }

  static Future<List<Map>> _discover(String key, List<Map> seeds) async {
    final songs = await ondeaHomeFeedSource
        .recommendations(key, seeds)
        .timeout(dailyMixRequestTimeout);
    return [for (final song in songs) ?cleanSong(song)];
  }

  /// The mix kept for today, if any (no work).
  static DailyMix? kept() {
    final mix = _read();
    return mix != null && mix.day == dailyKey(clock()) ? mix : null;
  }

  static DailyMix? _read() {
    final hive = store;
    if (hive is HiveDecouverteStore) unawaited(hive.open());
    return DailyMix.fromJson(store.read(_key), _cleanKept);
  }

  /// Songs read back from the store: [cleanSong] for network songs; phone
  /// files kept as they were saved (their own fields).
  static Map<String, dynamic>? _cleanKept(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['ytid'];
    if (id is! String || id.isEmpty) return null;
    final clean = cleanSong(raw);
    if (clean != null) return clean;
    if (!id.startsWith('local_')) return null;
    return {
      for (final entry in raw.entries)
        if (entry.key is String &&
            (entry.value is String ||
                entry.value is num ||
                entry.value is bool))
          entry.key as String: entry.value,
    };
  }

  /// Today's mix: the kept one, or a new one (once at a time).
  static Future<DailyMix> today() {
    final mix = kept();
    if (mix != null) return Future.value(mix);
    return _making ??= _make().whenComplete(() => _making = null);
  }

  static Future<DailyMix> _make() async {
    final hive = store;
    if (hive is HiveDecouverteStore) await hive.open();
    final now = clock();
    final day = dailyKey(now);
    final before = _read();
    final yesterday = before == null
        ? <String>{}
        : before.day == day
        ? before.previous
        : before.ids;
    final input = inputs();
    final profile = input.profile;
    final isOnline = online();

    final library = isOnline ? input : _downloadsOnly(input);
    final firstPools = dailyMixPools(
      liked: library.liked,
      topSongs: library.topSongs,
      recent: library.recent,
      discoveries: isOnline ? const [] : library.downloads,
      lastPlayed: (id) => profile?.lastPlayed(id),
      now: now,
    );

    var discoveries = <Map>[];
    if (isOnline) {
      discoveries = await _discoveries(day, firstPools.favourites, profile);
    }
    final pools = isOnline
        ? dailyMixPools(
            liked: library.liked,
            topSongs: library.topSongs,
            recent: library.recent,
            discoveries: discoveries,
            lastPlayed: (id) => profile?.lastPlayed(id),
            now: now,
          )
        : firstPools;

    final songs = pickDailyMix(
      day: now,
      favourites: pools.favourites,
      forgotten: pools.forgotten,
      discoveries: pools.discoveries,
      yesterday: yesterday,
      score: profile == null ? null : (s) => profile.affinity(s, at: now),
      excluded: profile?.isExcluded,
    );
    final mix = DailyMix(
      day: day,
      songs: [
        for (final song in songs)
          {
            for (final entry in song.entries)
              if (entry.key is String) entry.key as String: entry.value,
          },
      ],
      previous: yesterday,
      offline: !isOnline,
    );
    if (isOnline && mix.songs.isNotEmpty) {
      await store.write(_key, mix.toJson());
      changes.value++;
    }
    return mix;
  }

  /// The library reduced to the downloaded songs (offline).
  static DailyMixInputs _downloadsOnly(DailyMixInputs input) {
    final ids = {
      for (final song in input.downloads)
        if (song is Map) song['ytid']?.toString(),
    };
    bool on(Object? song) => song is Map && ids.contains(song['ytid']);
    return DailyMixInputs(
      liked: input.liked.where(on).toList(),
      topSongs: input.topSongs.where(on).toList(),
      recent: input.recent.where(on).toList(),
      downloads: input.downloads,
      profile: input.profile,
    );
  }

  /// Songs not in the library, close to the favourite artists: Musify's
  /// recommendations for a few songs of different favourite artists, then
  /// the week's discoveries kept by Home.
  static Future<List<Map>> _discoveries(
    String day,
    List<Map> favourites,
    TasteProfile? profile,
  ) async {
    final seeds = <Map>[];
    final artists = <String>{};
    for (final song in favourites) {
      if (seeds.length >= 5) break;
      final id = song['ytid']?.toString() ?? '';
      if (cleanSong(song) == null || id.startsWith('local_')) continue;
      final artist = (song['artist']?.toString() ?? '').toLowerCase();
      if (artists.add(artist)) seeds.add(song);
    }
    final found = <Map>[];
    if (seeds.isNotEmpty) {
      try {
        found.addAll(await discover('breeze-daily-$day', seeds));
      } catch (e) {
        logger.log('Breeze daily mix: discoveries failed', error: e);
      }
    }
    try {
      found.addAll(HomeFeedCache.read()?.discoveries?.songs ?? const []);
    } catch (_) {}
    return found;
  }
}
