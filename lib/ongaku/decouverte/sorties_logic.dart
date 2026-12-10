/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.3 « Sorties »: the pure part of the new releases of the
/// followed artists. Which artists to check, what is new since last time,
/// what is kept and what the notifications say. No Flutter, no Hive, no
/// network: everything here is unit-tested.
library;

import 'package:musify/ongaku/explore/explore_models.dart'
    show isSafeBrowseId, isSafeImageUrl;

/// The most artists checked in one pass; with more, the next pass goes on
/// from where this one stopped.
const sortiesArtistsPerCheck = 100;

/// Ids remembered per artist (an artist page shows far fewer releases).
const sortiesSeenPerArtist = 200;

/// Releases kept for the « Sorties » page.
const sortiesKept = 60;

/// At most one check every so often at app start.
const sortiesCheckEvery = Duration(hours: 12);

/// Individual notifications at most; more are only counted in the summary.
const sortiesMaxNotifications = 5;

/// A followed artist: its YouTube Music channel id and its name.
typedef FollowedArtist = ({String id, String name});

/// The followed artists of Library > Artistes (Musify keeps them among the
/// liked playlists, `isArtist` or `source: youtube-artist`), without
/// duplicates or unusable ids.
List<FollowedArtist> followedArtistsFrom(List likedPlaylists) {
  final seen = <String>{};
  final result = <FollowedArtist>[];
  for (final raw in likedPlaylists) {
    if (raw is! Map) continue;
    final isArtist =
        raw['isArtist'] == true ||
        raw['source']?.toString() == 'youtube-artist';
    if (!isArtist) continue;
    final id = raw['ytid']?.toString().trim() ?? '';
    if (id.isEmpty || !isSafeBrowseId(id) || !seen.add(id)) continue;
    final name = raw['title']?.toString().trim() ?? '';
    result.add((id: id, name: name));
  }
  return result;
}

/// The artists to check now: all of them when they fit in [limit], else
/// [limit] of them starting at [offset] (wrapping round). Also returns the
/// offset of the next pass.
({List<FollowedArtist> artists, int nextOffset}) artistsToCheck(
  List<FollowedArtist> all, {
  required int offset,
  int limit = sortiesArtistsPerCheck,
}) {
  if (all.length <= limit) return (artists: all, nextOffset: 0);
  final start = offset < 0 || offset >= all.length ? 0 : offset;
  return (
    artists: [for (var i = 0; i < limit; i++) all[(start + i) % all.length]],
    nextOffset: (start + limit) % all.length,
  );
}

/// Whether a check may run at app start: never checked, the clock went
/// back, or [every] has passed.
bool shouldCheckSorties({
  required DateTime? lastCheck,
  required DateTime now,
  Duration every = sortiesCheckEvery,
}) {
  if (lastCheck == null) return true;
  if (lastCheck.isAfter(now)) return true;
  return now.difference(lastCheck) >= every;
}

/// One release of a followed artist (an album, a single or an EP).
class SortieRelease {
  const SortieRelease({
    required this.id,
    required this.title,
    required this.artist,
    required this.artistId,
    required this.foundAt,
    this.image,
    this.year,
    this.type,
    this.opened = false,
  });

  /// YouTube Music browse id of the release (opens Musify's album page).
  final String id;
  final String title;
  final String artist;
  final String artistId;
  final String? image;
  final int? year;

  /// « Album », « Single », « EP »... as the artist page says it.
  final String? type;

  /// When this app first saw it.
  final DateTime foundAt;

  /// Opened from the « Sorties » page or a notification (no more dot).
  final bool opened;

  SortieRelease copyWith({bool? opened}) => SortieRelease(
    id: id,
    title: title,
    artist: artist,
    artistId: artistId,
    foundAt: foundAt,
    image: image,
    year: year,
    type: type,
    opened: opened ?? this.opened,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'artistId': artistId,
    'foundAt': foundAt.millisecondsSinceEpoch,
    'image': ?image,
    'year': ?year,
    'type': ?type,
    if (opened) 'opened': true,
  };

  static const _maxText = 200;

  static String? _text(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty) return null;
    return text.length > _maxText ? text.substring(0, _maxText) : text;
  }

  static SortieRelease? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = _text(raw['title']);
    final artistId = raw['artistId'];
    final found = raw['foundAt'];
    if (id is! String || !isSafeBrowseId(id) || title == null) return null;
    if (artistId is! String || !isSafeBrowseId(artistId)) return null;
    if (found is! int) return null;
    final image = raw['image'];
    final year = raw['year'];
    return SortieRelease(
      id: id,
      title: title,
      artist: _text(raw['artist']) ?? '',
      artistId: artistId,
      foundAt: DateTime.fromMillisecondsSinceEpoch(found),
      image: image is String && isSafeImageUrl(image) ? image : null,
      year: year is int && year > 1900 && year < 3000 ? year : null,
      type: _text(raw['type']),
      opened: raw['opened'] == true,
    );
  }

  /// A release as Musify's artist page gives it (`releases` of
  /// `getArtistProfile`), checked field by field; null when unusable.
  static SortieRelease? fromArtistPage(
    Object? raw, {
    required FollowedArtist artist,
    required DateTime now,
  }) {
    if (raw is! Map) return null;
    final id = raw['ytid'];
    final title = _text(raw['title']);
    if (id is! String || !isSafeBrowseId(id) || title == null) return null;
    final image = raw['image'];
    final year = int.tryParse(raw['year']?.toString() ?? '');
    return SortieRelease(
      id: id,
      title: title,
      artist: _text(raw['artist']) ?? artist.name,
      artistId: artist.id,
      foundAt: now,
      image: image is String && isSafeImageUrl(image) ? image : null,
      year: year != null && year > 1900 && year < 3000 ? year : null,
      type: _text(raw['releaseType']),
    );
  }

  /// The map Musify's album page expects.
  Map<String, dynamic> toAlbumMap() => {
    'ytid': id,
    'title': title,
    'artist': artist,
    'image': ?image,
    if (year != null) 'year': '$year',
    'source': 'youtube-album',
    'isAlbum': true,
  };
}

/// What one artist's page brings, compared with what was seen before.
///
/// [seen] is null the first time an artist is checked: everything is only
/// recorded, nothing is new (following an artist is not a release). A
/// release counts as new only when its id was never seen and it is from
/// this year or the last one (or has no year): an old album that shows up
/// on the page again is not news.
({List<SortieRelease> fresh, List<String> seen}) diffArtistReleases({
  required List<String>? seen,
  required List<SortieRelease> fetched,
  required DateTime now,
  int keep = sortiesSeenPerArtist,
}) {
  final known = {...?seen};
  final fresh = <SortieRelease>[];
  final pageIds = <String>[];
  final pageSet = <String>{};
  for (final release in fetched) {
    if (!pageSet.add(release.id)) continue;
    pageIds.add(release.id);
    if (seen == null || known.contains(release.id)) continue;
    final year = release.year;
    if (year != null && year < now.year - 1) continue;
    fresh.add(release);
  }
  final merged = [
    ...pageIds,
    for (final id in seen ?? const <String>[])
      if (!pageSet.contains(id)) id,
  ];
  return (
    fresh: fresh,
    seen: merged.length > keep ? merged.sublist(0, keep) : merged,
  );
}

/// The releases of the « Sorties » page: [fresh] joined to [current],
/// newest first (found later, then the later year), one per id, at most
/// [keep].
List<SortieRelease> mergeSorties(
  List<SortieRelease> current,
  List<SortieRelease> fresh, {
  int keep = sortiesKept,
}) {
  final byId = <String, SortieRelease>{};
  for (final release in [...fresh, ...current]) {
    byId.putIfAbsent(release.id, () => release);
  }
  final list = byId.values.toList()..sort(compareSorties);
  return list.length > keep ? list.sublist(0, keep) : list;
}

/// Newest first: found later, then the later year, then the title.
int compareSorties(SortieRelease a, SortieRelease b) {
  final byFound = b.foundAt.compareTo(a.foundAt);
  if (byFound != 0) return byFound;
  final byYear = (b.year ?? 0).compareTo(a.year ?? 0);
  if (byYear != 0) return byYear;
  return a.title.compareTo(b.title);
}

/// Everything « Sorties » keeps between launches.
class SortiesState {
  const SortiesState({
    this.seen = const {},
    this.releases = const [],
    this.lastCheck,
    this.offset = 0,
  });

  /// Release ids already seen, per artist id.
  final Map<String, List<String>> seen;

  /// The « Sorties » page, newest first.
  final List<SortieRelease> releases;
  final DateTime? lastCheck;

  /// Where the next pass starts when more artists are followed than one
  /// pass checks.
  final int offset;

  int get unopened => releases.where((r) => !r.opened).length;

  SortiesState copyWith({
    Map<String, List<String>>? seen,
    List<SortieRelease>? releases,
    DateTime? lastCheck,
    int? offset,
  }) => SortiesState(
    seen: seen ?? this.seen,
    releases: releases ?? this.releases,
    lastCheck: lastCheck ?? this.lastCheck,
    offset: offset ?? this.offset,
  );

  /// [id] marked opened.
  SortiesState opened(String id) => copyWith(
    releases: [
      for (final r in releases)
        if (r.id == id) r.copyWith(opened: true) else r,
    ],
  );

  SortiesState allOpened() =>
      copyWith(releases: [for (final r in releases) r.copyWith(opened: true)]);

  Map<String, dynamic> toJson() => {
    'v': 1,
    'seen': seen,
    'releases': [for (final r in releases) r.toJson()],
    if (lastCheck != null) 'lastCheck': lastCheck!.millisecondsSinceEpoch,
    'offset': offset,
  };

  static SortiesState fromJson(Object? raw) {
    if (raw is! Map || raw['v'] != 1) return const SortiesState();
    final seen = <String, List<String>>{};
    final rawSeen = raw['seen'];
    if (rawSeen is Map) {
      for (final MapEntry(:key, :value) in rawSeen.entries) {
        if (key is! String || !isSafeBrowseId(key) || value is! List) continue;
        seen[key] = [
          for (final id in value.take(sortiesSeenPerArtist))
            if (id is String && isSafeBrowseId(id)) id,
        ];
      }
    }
    final rawReleases = raw['releases'];
    final releases = rawReleases is List
        ? ([
            for (final r in rawReleases.take(sortiesKept))
              ?SortieRelease.fromJson(r),
          ]..sort(compareSorties))
        : <SortieRelease>[];
    final last = raw['lastCheck'];
    final offset = raw['offset'];
    return SortiesState(
      seen: seen,
      releases: releases,
      lastCheck: last is int ? DateTime.fromMillisecondsSinceEpoch(last) : null,
      offset: offset is int && offset >= 0 ? offset : 0,
    );
  }
}

/// One notification to show: its id is stable for a release, its payload
/// is the release id the tap opens.
typedef SortieNotice = ({int id, String title, String body, String payload});

/// The notifications for [fresh]: one per release (at most [max]) and,
/// with several, a summary that groups them. [single] writes « Nouveau :
/// <titre> de <artiste> », [several] the summary's title.
({List<SortieNotice> items, SortieNotice? summary}) planSortieNotices(
  List<SortieRelease> fresh, {
  required String Function(String title, String artist) single,
  required String Function(int count) several,
  required String Function(SortieRelease release) detail,
  int max = sortiesMaxNotifications,
}) {
  if (fresh.isEmpty) return (items: const [], summary: null);
  final items = [
    for (final release in fresh.take(max))
      (
        id: notificationIdOf(release.id),
        title: single(release.title, release.artist),
        body: detail(release),
        payload: release.id,
      ),
  ];
  if (fresh.length == 1) return (items: items, summary: null);
  return (
    items: items,
    summary: (
      id: sortiesSummaryNotificationId,
      title: several(fresh.length),
      body: [for (final r in fresh.take(max)) r.artist]
          .where((a) => a.isNotEmpty)
          .toSet()
          .join(', '),
      payload: '',
    ),
  );
}

/// The summary's notification id (the page opens on tap).
const sortiesSummaryNotificationId = 230000;

/// A stable notification id for a release id (never the summary's).
int notificationIdOf(String releaseId) {
  var hash = 17;
  for (final unit in releaseId.codeUnits) {
    hash = (hash * 31 + unit) & 0x3fffffff;
  }
  return hash == sortiesSummaryNotificationId ? hash + 1 : hash;
}
