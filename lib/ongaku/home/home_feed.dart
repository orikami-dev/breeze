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

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/explore/explore_models.dart'
    show isSafeBrowseId, isSafeImageUrl;
import 'package:musify/ongaku/home/home_shelves.dart' show topRecentArtists;
import 'package:musify/ongaku/lecteur/playback_device.dart';
import 'package:musify/ongaku/navigation/ondea_cache.dart';
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart' show dayPartOf;
import 'package:musify/services/artist_service.dart' show getArtistProfile;
import 'package:musify/services/common_services.dart'
    show getRecommendedSongsForPlaylist;

/// The network part of Home: the daily mixes, the new releases of the
/// artists heard most and "Parce que tu as écouté". Built from Musify's
/// recommendations (related songs of seed songs) and artist pages, saved in
/// Hive so Home shows the last copy at once.

/// Where the Home feed comes from. Replaced by a fake in tests.
abstract class HomeFeedSource {
  /// Songs related to [seeds] (Musify's playlist recommendations).
  Future<List<Map>> recommendations(String key, List<Map> seeds);

  /// The artist page of [id], with its `releases`.
  Future<Map?> artistProfile(String id, String name);
}

class MusifyHomeFeedSource implements HomeFeedSource {
  const MusifyHomeFeedSource();

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) async =>
      (await getRecommendedSongsForPlaylist(
        key,
        seeds,
      )).whereType<Map>().toList();

  @override
  Future<Map?> artistProfile(String id, String name) =>
      getArtistProfile(id, preferredName: name);
}

HomeFeedSource ondeaHomeFeedSource = const MusifyHomeFeedSource();

/// Network timeout of one Home request (the requests run side by side).
/// Breeze 3.3: longer on a TV, where only two songs are asked at a time
/// (`BreezeRelated`): Accueil shows its last copy meanwhile.
Duration get homeRequestTimeout =>
    Duration(seconds: BreezePlaybackDevice.slow ? 90 : 25);

// ------------------------------------------------------------------ model

/// The keys a song keeps in the Home cache, all plain values.
const _songKeys = {
  'ytid',
  'title',
  'artist',
  'artistId',
  'videoAuthor',
  'image',
  'lowResImage',
  'highResImage',
  'duration',
  'isLive',
};

/// A song map Musify can play, reduced to plain values; null when it has no
/// usable id or title. Local files never come from the network.
Map<String, dynamic>? cleanSong(Object? raw) {
  if (raw is! Map) return null;
  final ytid = raw['ytid'];
  final title = raw['title'];
  if (ytid is! String || !isSafeBrowseId(ytid) || ytid.startsWith('local_')) {
    return null;
  }
  if (title is! String || title.trim().isEmpty) return null;
  final song = <String, dynamic>{};
  for (final key in _songKeys) {
    final value = raw[key];
    if (value is String) {
      final isImage = key.toLowerCase().contains('image');
      if (isImage && value.isNotEmpty && !isSafeImageUrl(value)) continue;
      song[key] = value;
    } else if (value is int || value is bool) {
      song[key] = value;
    }
  }
  return song;
}

List<Map<String, dynamic>> _cleanSongs(Object? raw) => raw is List
    ? [for (final song in raw) ?cleanSong(song)]
    : <Map<String, dynamic>>[];

/// A release of an artist page (album, single or EP), reduced the same way.
Map<String, dynamic>? cleanRelease(Object? raw) {
  if (raw is! Map) return null;
  final ytid = raw['ytid'];
  final title = raw['title'];
  if (ytid is! String || !isSafeBrowseId(ytid)) return null;
  if (title is! String || title.trim().isEmpty) return null;
  final image = raw['image'];
  return {
    'ytid': ytid,
    'title': title,
    if (image is String && isSafeImageUrl(image)) 'image': image,
    for (final key in ['year', 'releaseType', 'artist', 'artistId'])
      if (raw[key] is String) key: raw[key],
    'source': 'youtube-album',
    'isAlbum': true,
  };
}

/// One "Mix du jour": related songs of a few songs heard most, with some of
/// those songs in it.
class HomeMix {
  const HomeMix({
    required this.id,
    required this.number,
    required this.artists,
    required this.songs,
  });

  final String id;
  final int number;
  final List<String> artists;
  final List<Map<String, dynamic>> songs;

  Map<String, dynamic> toJson() => {
    'id': id,
    'number': number,
    'artists': artists,
    'songs': songs,
  };

  static HomeMix? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final number = raw['number'];
    if (id is! String || !isSafeBrowseId(id) || number is! int) return null;
    final songs = _cleanSongs(raw['songs']);
    if (songs.isEmpty) return null;
    final artists = raw['artists'];
    return HomeMix(
      id: id,
      number: number,
      artists: artists is List ? artists.whereType<String>().toList() : [],
      songs: songs,
    );
  }
}

/// "Parce que tu as écouté [seed]".
class HomeBecause {
  const HomeBecause({required this.seed, required this.songs});

  final Map<String, dynamic> seed;
  final List<Map<String, dynamic>> songs;

  Map<String, dynamic> toJson() => {'seed': seed, 'songs': songs};

  static HomeBecause? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final seed = cleanSong(raw['seed']);
    final songs = _cleanSongs(raw['songs']);
    if (seed == null || songs.isEmpty) return null;
    return HomeBecause(seed: seed, songs: songs);
  }
}

/// Id of the discoveries' list page (`/home/mix/discoveries`).
const discoveriesListId = 'discoveries';

/// "Découvertes de la semaine": songs by artists the user hears little or
/// not at all, near the favourites, renewed each Monday ([week]).
class HomeDiscoveries {
  const HomeDiscoveries({required this.week, required this.songs});

  /// Monday of the week they were made for (`yyyy-mm-dd`).
  final String week;
  final List<Map<String, dynamic>> songs;

  Map<String, dynamic> toJson() => {'week': week, 'songs': songs};

  static final _week = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  static HomeDiscoveries? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final week = raw['week'];
    if (week is! String || !_week.hasMatch(week)) return null;
    final songs = _cleanSongs(raw['songs']);
    if (songs.isEmpty) return null;
    return HomeDiscoveries(week: week, songs: songs);
  }
}

/// What the taste profile brings to Home (`lib/ongaku/reco/`): null keeps
/// Musify's plain recommendations.
class HomeReco {
  const HomeReco({
    required this.profile,
    this.liked = const [],
    this.discoveryShare = defaultDiscoveryShare,
    this.personal = true,
  });

  final TasteProfile profile;

  /// The favourites, newest first.
  final List liked;
  final double discoveryShare;

  /// "Personnaliser mes recommandations" is on.
  final bool personal;

  /// Mixes are made again when the part of the day changes.
  String slotAt(DateTime now) => personal ? dayPartOf(now).name : '';
}

class HomeFeed {
  const HomeFeed({
    this.mixes = const [],
    this.releases = const [],
    this.because,
    this.mixDay = '',
    this.mixSlot = '',
    this.discoveries,
  });

  final List<HomeMix> mixes;
  final List<Map<String, dynamic>> releases;
  final HomeBecause? because;

  /// The day the mixes were made (`yyyy-mm-dd`): they stay the same all day.
  final String mixDay;

  /// The part of the day the mixes were made for, when personal ('' when
  /// not): they change with it.
  final String mixSlot;

  final HomeDiscoveries? discoveries;

  bool get isEmpty =>
      mixes.isEmpty &&
      releases.isEmpty &&
      because == null &&
      discoveries == null;

  Map<String, dynamic> toJson() => {
    'v': 1,
    'mixDay': mixDay,
    if (mixSlot.isNotEmpty) 'mixSlot': mixSlot,
    'mixes': [for (final mix in mixes) mix.toJson()],
    'releases': releases,
    'because': ?because?.toJson(),
    'discoveries': ?discoveries?.toJson(),
  };

  static final _slot = RegExp(r'^[a-z]{0,12}$');

  static HomeFeed? fromJson(Object? raw) {
    if (raw is! Map || raw['v'] != 1) return null;
    final mixes = raw['mixes'];
    final releases = raw['releases'];
    final day = raw['mixDay'];
    final slot = raw['mixSlot'];
    return HomeFeed(
      mixDay: day is String ? day : '',
      mixSlot: slot is String && _slot.hasMatch(slot) ? slot : '',
      mixes: mixes is List ? [for (final m in mixes) ?HomeMix.fromJson(m)] : [],
      releases: releases is List
          ? [for (final r in releases) ?cleanRelease(r)]
          : [],
      because: HomeBecause.fromJson(raw['because']),
      discoveries: HomeDiscoveries.fromJson(raw['discoveries']),
    );
  }

  /// The mix or the "because" list opened from Home ([id] `because`).
  ({String? seedTitle, List<Map<String, dynamic>> songs, HomeMix? mix})?
  songList(String id) {
    if (id == 'because') {
      final because = this.because;
      return because == null
          ? null
          : (
              seedTitle: because.seed['title']?.toString(),
              songs: because.songs,
              mix: null,
            );
    }
    final mix = mixes.where((m) => m.id == id).firstOrNull;
    return mix == null ? null : (seedTitle: null, songs: mix.songs, mix: mix);
  }
}

/// The last Home feed, in Hive's cache box.
abstract final class HomeFeedCache {
  static const key = 'ondea_home_feed_v1';

  static HomeFeed? read() => HomeFeed.fromJson(OndeaCache.read(key));

  static Future<void> write(HomeFeed feed) =>
      OndeaCache.write(key, feed.toJson());
}

// ------------------------------------------------------------- seeds

String dayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Songs the mixes grow from: the most played of the month first, then the
/// songs played last. Local files and duplicates are left out.
List<Map<String, dynamic>> mixCandidates({
  required List topSongs,
  required List recent,
}) {
  final seen = <String>{};
  return [
    for (final raw in [...topSongs, ...recent])
      if (cleanSong(raw) case final song?)
        if (seen.add(song['ytid'] as String)) song,
  ];
}

String _artistKey(Map song) =>
    (song['artist']?.toString() ?? '').trim().toLowerCase();

/// Splits [candidates] into up to [mixes] groups of seeds, each around its
/// own artists (dealt round-robin in order of importance), at most
/// [perMix] songs each.
List<List<Map<String, dynamic>>> mixSeedGroups(
  List<Map<String, dynamic>> candidates, {
  int mixes = 3,
  int perMix = 4,
}) {
  final byArtist = <String, List<Map<String, dynamic>>>{};
  for (final song in candidates) {
    byArtist.putIfAbsent(_artistKey(song), () => []).add(song);
  }
  final artists = byArtist.keys.toList();
  final count = artists.length.clamp(0, mixes);
  if (count == 0) return const [];
  final groups = [for (var i = 0; i < count; i++) <Map<String, dynamic>>[]];
  final groupArtists = [for (var i = 0; i < count; i++) <String>[]];
  for (final (index, artist) in artists.indexed) {
    groupArtists[index % count].add(artist);
  }
  for (var i = 0; i < count; i++) {
    // Round-robin over the group's artists, so one artist doesn't take it all.
    final queues = [
      for (final artist in groupArtists[i]) [...byArtist[artist]!],
    ];
    while (groups[i].length < perMix && queues.any((q) => q.isNotEmpty)) {
      for (final queue in queues) {
        if (queue.isNotEmpty && groups[i].length < perMix) {
          groups[i].add(queue.removeAt(0));
        }
      }
    }
  }
  return groups;
}

/// The song "Parce que tu as écouté" is about: the last one played that is
/// not already a mix seed (or the last one played).
Map<String, dynamic>? becauseSeed(List recent, {Set<String> avoid = const {}}) {
  final songs = [for (final raw in recent.take(30)) ?cleanSong(raw)];
  return songs.where((s) => !avoid.contains(s['ytid'])).firstOrNull ??
      songs.firstOrNull;
}

/// The newest releases of [profiles] (this year and the last), newest
/// first, at most [perArtist] per artist, dealt round-robin across artists.
List<Map<String, dynamic>> latestReleases(
  List<Map> profiles, {
  required int year,
  int perArtist = 3,
  int limit = 12,
}) {
  final perProfile = <List<Map<String, dynamic>>>[];
  for (final profile in profiles) {
    final releases = profile['releases'];
    if (releases is! List) continue;
    final recent = <(int, Map<String, dynamic>)>[];
    for (final raw in releases) {
      final release = cleanRelease(raw);
      final releaseYear = int.tryParse(release?['year']?.toString() ?? '');
      if (release == null || releaseYear == null || releaseYear < year - 1) {
        continue;
      }
      release['artist'] ??= profile['title']?.toString();
      recent.add((releaseYear, release));
    }
    // Stable sort: same-year releases keep the page's order.
    final sorted = [...recent.indexed]
      ..sort((a, b) {
        final byYear = b.$2.$1.compareTo(a.$2.$1);
        return byYear != 0 ? byYear : a.$1.compareTo(b.$1);
      });
    final picks = [for (final entry in sorted.take(perArtist)) entry.$2.$2];
    if (picks.isNotEmpty) perProfile.add(picks);
  }
  final result = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (var round = 0; round < perArtist; round++) {
    for (final picks in perProfile) {
      if (round < picks.length && seen.add(picks[round]['ytid'] as String)) {
        result.add(picks[round]);
      }
    }
  }
  // Newest year first overall, artists still interleaved inside a year.
  final years = {
    for (final r in result) r['ytid']: int.parse(r['year'].toString()),
  };
  final ordered = [...result.indexed]
    ..sort((a, b) {
      final byYear = years[b.$2['ytid']]!.compareTo(years[a.$2['ytid']]!);
      return byYear != 0 ? byYear : a.$1.compareTo(b.$1);
    });
  return [for (final entry in ordered.take(limit)) entry.$2];
}

/// A mix: the related songs, with a seed song every few songs so the mix
/// mixes the familiar with the new.
List<Map<String, dynamic>> weaveMix(
  List<Map<String, dynamic>> seeds,
  List<Map<String, dynamic>> related, {
  int every = 4,
  int limit = 30,
}) {
  final seen = <String>{};
  final result = <Map<String, dynamic>>[];
  final seedQueue = [...seeds];
  for (final (index, song) in related.indexed) {
    if (index % every == 0 && seedQueue.isNotEmpty) {
      final seed = seedQueue.removeAt(0);
      if (seen.add(seed['ytid'] as String)) result.add(seed);
    }
    if (seen.add(song['ytid'] as String)) result.add(song);
    if (result.length >= limit) break;
  }
  return result;
}

// ------------------------------------------------------------- building

/// What a refresh brought: the new feed, whether there was anything to ask
/// for (some listening history) and whether any answer came back.
typedef HomeFeedResult = ({HomeFeed feed, bool asked, bool answered});

Future<HomeFeedResult> buildHomeFeed({
  required HomeFeedSource source,
  required List topSongs,
  required List recent,
  required DateTime now,
  HomeFeed? previous,
  bool rebuildMixes = false,
  HomeReco? reco,
}) async {
  final day = dayKey(now);
  final slot = reco?.slotAt(now) ?? '';
  final plain = mixCandidates(topSongs: topSongs, recent: recent);
  final personal = reco != null && reco.personal;
  // Ondéa: with the taste profile, the favourites too, best for the moment
  // first; songs skipped often, set aside or by a blocked artist left out.
  final List<Map<String, dynamic>> candidates;
  if (reco == null) {
    candidates = plain;
  } else {
    final plainIds = {for (final song in plain) song['ytid']};
    candidates = personalSeeds(
      candidates: [
        ...plain,
        if (personal)
          for (final song in mixCandidates(
            topSongs: reco.liked.take(200).toList(),
            recent: const [],
          ))
            if (!plainIds.contains(song['ytid'])) song,
      ],
      profile: reco.profile,
      now: now,
    );
  }
  final groups = mixSeedGroups(candidates, perMix: personal ? 5 : 4);
  final keepMixes =
      !rebuildMixes &&
      previous != null &&
      previous.mixDay == day &&
      previous.mixSlot == slot &&
      previous.mixes.isNotEmpty;

  Future<List<Map<String, dynamic>>> related(String key, List<Map> seeds) =>
      source
          .recommendations(key, seeds)
          .timeout(homeRequestTimeout)
          .then(_cleanSongs, onError: (_) => <Map<String, dynamic>>[]);

  final mixPrefix = slot.isEmpty ? 'mix-$day' : 'mix-$day-$slot';

  // Mixes.
  final mixesFuture = keepMixes
      ? Future.value(previous.mixes)
      : Future.wait([
          for (final (index, seeds) in groups.indexed)
            related('ondea-$mixPrefix-$index', seeds).then((songs) {
              if (songs.length < 4) return null;
              final mixSongs = !personal
                  ? weaveMix(
                      seeds.take(3).toList(),
                      reco == null
                          ? songs
                          : withoutExcluded(songs, reco.profile),
                    )
                  : buildPersonalMix(
                      seeds: seeds,
                      related: songs,
                      familiarPool: candidates,
                      profile: reco.profile,
                      now: now,
                      discoveryShare: reco.discoveryShare,
                    );
              if (mixSongs.length < 4) return null;
              return HomeMix(
                id: '$mixPrefix-${index + 1}',
                number: index + 1,
                artists: <String>{
                  for (final song in seeds)
                    if ((song['artist']?.toString() ?? '').isNotEmpty)
                      song['artist'].toString(),
                }.take(3).toList(),
                songs: mixSongs,
              );
            }),
        ]).then((mixes) => mixes.nonNulls.toList());

  // Because you listened.
  final seed = becauseSeed(
    recent,
    avoid: {
      for (final group in groups)
        for (final song in group) song['ytid'] as String,
    },
  );
  final becauseFuture = seed == null
      ? Future<HomeBecause?>.value()
      : related('ondea-because-${seed['ytid']}', [seed]).then((songs) {
          final kept = reco == null
              ? songs
              : withoutExcluded(songs, reco.profile);
          return kept.length < 3
              ? null
              : HomeBecause(seed: seed, songs: kept.take(20).toList());
        });

  // New releases of the artists heard most.
  final artists = topRecentArtists(recent, count: 4);
  final releasesFuture =
      Future.wait([
        for (final artist in artists)
          source
              .artistProfile(artist.id, artist.name)
              .timeout(homeRequestTimeout)
              .then((p) => p, onError: (_) => null),
      ]).then(
        (profiles) =>
            latestReleases(profiles.nonNulls.toList(), year: now.year),
      );

  // Ondéa: weekly discoveries, made again each Monday (not on a refresh).
  final week = weekKey(now);
  final keepDiscoveries = !personal || previous?.discoveries?.week == week;
  final discoveriesFuture = keepDiscoveries
      ? Future<HomeDiscoveries?>.value()
      : buildDiscoveries(
          related: related,
          pool: candidates,
          known: {
            for (final song in [...recent, ...reco.liked])
              if (song is Map) song['ytid']?.toString() ?? '',
          },
          profile: reco.profile,
          now: now,
        );

  final mixes = await mixesFuture;
  final because = await becauseFuture;
  final releases = await releasesFuture;
  final discoveries = await discoveriesFuture;

  final asked = groups.isNotEmpty || seed != null || artists.isNotEmpty;
  final answered =
      (!keepMixes && mixes.isNotEmpty) ||
      because != null ||
      releases.isNotEmpty ||
      discoveries != null;

  // A part that came back empty keeps its previous copy.
  return (
    feed: HomeFeed(
      mixDay: mixes.isNotEmpty ? (keepMixes ? previous.mixDay : day) : '',
      mixSlot: mixes.isNotEmpty ? (keepMixes ? previous.mixSlot : slot) : '',
      mixes: mixes.isNotEmpty ? mixes : (previous?.mixes ?? const []),
      because: because ?? previous?.because,
      releases: releases.isNotEmpty
          ? releases
          : (previous?.releases ?? const []),
      discoveries: discoveries ?? previous?.discoveries,
    ),
    asked: asked,
    answered: answered,
  );
}

/// The week's discoveries: YouTube Music's suggestions for a few songs of
/// each favourite artist, then, if that is not enough, for the best of
/// those suggestions; kept when at least eight songs came back.
Future<HomeDiscoveries?> buildDiscoveries({
  required Future<List<Map<String, dynamic>>> Function(
    String key,
    List<Map> seeds,
  )
  related,
  required List<Map<String, dynamic>> pool,
  required Set<String> known,
  required TasteProfile profile,
  required DateTime now,
}) async {
  final week = weekKey(now);
  final groups = discoverySeedGroups(pool: pool, profile: profile, now: now);
  if (groups.isEmpty) return null;
  final answers = await Future.wait([
    for (final (index, seeds) in groups.indexed)
      related('ondea-discover-$week-$index', seeds),
  ]);
  // A group of artists heard more counts more (groups are never empty).
  double weightOf(List<Map<String, dynamic>> seeds) {
    var total = 0.0;
    for (final seed in seeds) {
      total += profile.artistScoreOf(seed);
    }
    return (total / seeds.length).clamp(0.5, 3.0);
  }

  final weights = [for (final seeds in groups) weightOf(seeds)];
  final knownIds = {...known, for (final song in pool) song['ytid'] as String};
  var picks = pickDiscoveries(
    answers: answers,
    profile: profile,
    known: knownIds,
    weights: weights,
  );
  if (picks.isNotEmpty && picks.length < discoveriesSize) {
    final more = await related(
      'ondea-discover-$week-more',
      picks.take(5).toList(),
    );
    picks = pickDiscoveries(
      answers: [...answers, more],
      profile: profile,
      known: knownIds,
      weights: [...weights, 0.5],
    );
  }
  return picks.length < 8 ? null : HomeDiscoveries(week: week, songs: picks);
}

/// Keeps the Home feed: the saved copy at once, then a refresh in the
/// background.
class HomeFeedController extends ChangeNotifier {
  HomeFeedController({
    required this.topSongs,
    required this.recent,
    required this.isOffline,
    this.source,
    this.reco,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       feed = HomeFeedCache.read();

  final List Function() topSongs;
  final List Function() recent;
  final bool Function() isOffline;

  /// Where the feed comes from; [ondeaHomeFeedSource] when null.
  final HomeFeedSource? source;

  /// The taste profile's part (Ondéa recommendations), if any.
  final HomeReco? Function()? reco;
  final DateTime Function() _clock;

  HomeFeed? feed;

  /// A refresh is running.
  bool loading = false;

  /// The last refresh asked and got nothing back (no connection): the saved
  /// copy is what is shown.
  bool unreachable = false;

  bool _disposed = false;

  /// Saved copies younger than this are not fetched again on opening.
  static const freshFor = Duration(minutes: 30);

  Future<void> refresh({bool force = false}) async {
    if (loading) return;
    if (isOffline()) {
      unreachable = false;
      _notify();
      return;
    }
    final now = _clock();
    final current = feed;
    HomeReco? taste;
    try {
      taste = reco?.call();
    } catch (_) {
      taste = null;
    }
    final discoveries = current?.discoveries;
    if (!force &&
        current != null &&
        current.mixDay == dayKey(now) &&
        current.mixSlot == (taste?.slotAt(now) ?? '') &&
        (discoveries == null ||
            taste == null ||
            discoveries.week == weekKey(now)) &&
        OndeaCache.isFresh(HomeFeedCache.key, freshFor, now: now)) {
      return;
    }
    loading = true;
    _notify();
    try {
      final result = await buildHomeFeed(
        source: source ?? ondeaHomeFeedSource,
        topSongs: topSongs(),
        recent: recent(),
        now: now,
        previous: current,
        rebuildMixes: force,
        reco: taste,
      );
      if (_disposed) return;
      unreachable = result.asked && !result.answered;
      if (result.answered) {
        feed = result.feed;
        await HomeFeedCache.write(result.feed);
      }
    } catch (_) {
      unreachable = true;
    } finally {
      loading = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
