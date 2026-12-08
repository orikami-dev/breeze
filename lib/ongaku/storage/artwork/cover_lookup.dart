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
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/storage/artwork/artwork_urls.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// What a lookup found for one artist and title, kept between launches.
class CoverLookupResult {
  const CoverLookupResult({required this.url, required this.at, this.source});

  /// A result saying nothing was found (or the services failed: see
  /// [source] 'error').
  const CoverLookupResult.none({required this.at, this.source}) : url = null;

  factory CoverLookupResult.fromJson(Map json) {
    final url = json['url'];
    final at = json['at'];
    final source = json['source'];
    return CoverLookupResult(
      url: url is String && _safeImageUrl(url) ? url : null,
      at: DateTime.fromMillisecondsSinceEpoch(at is int ? at : 0),
      source: source is String ? source : null,
    );
  }

  final String? url;
  final DateTime at;

  /// 'itunes', 'musicbrainz', 'error' or null for "not found".
  final String? source;

  bool get found => url != null;

  Map<String, Object?> toJson() => {
    'url': url,
    'at': at.millisecondsSinceEpoch,
    'source': source,
  };

  /// How long a result is trusted: found covers rarely change, a miss is
  /// looked up again after two weeks, a failure (timeout, server error)
  /// after an hour.
  Duration get lifetime => found
      ? const Duration(days: 180)
      : source == 'error'
      ? const Duration(hours: 1)
      : const Duration(days: 14);

  bool isFresh(DateTime now) => now.difference(at) < lifetime;
}

/// Where lookup results are kept. [read] is synchronous so lists can show a
/// known cover in their first frame.
abstract class CoverLookupStore {
  CoverLookupResult? read(String key);
  Future<void> write(String key, CoverLookupResult result);
}

/// Store for tests and for platforms without storage.
class MemoryCoverLookupStore implements CoverLookupStore {
  final Map<String, CoverLookupResult> values = {};

  @override
  CoverLookupResult? read(String key) => values[key];

  @override
  Future<void> write(String key, CoverLookupResult result) async =>
      values[key] = result;
}

/// Runs calls one at a time, at least [spacing] apart: MusicBrainz asks for
/// one request per second, Apple for about twenty a minute.
class PoliteRateLimiter {
  PoliteRateLimiter(this.spacing, {this.maxWaiting = 40});

  final Duration spacing;

  /// Calls beyond this many waiting are refused ([RateLimitFull]) so a long
  /// list scrolled quickly does not queue hundreds of lookups.
  final int maxWaiting;

  Future<void> _tail = Future.value();
  int _waiting = 0;

  Future<T> run<T>(Future<T> Function() action) {
    if (_waiting >= maxWaiting) {
      return Future.error(const RateLimitFull());
    }
    _waiting++;
    final result = _tail.then((_) {
      _waiting--;
      return action();
    });
    _tail = result
        .then((_) {}, onError: (_) {})
        .then(
          (_) =>
              spacing == Duration.zero ? null : Future<void>.delayed(spacing),
        );
    return result;
  }
}

/// Thrown when too many lookups are already waiting.
class RateLimitFull implements Exception {
  const RateLimitFull();
}

class _Transient implements Exception {
  const _Transient(this.reason);
  final String reason;
  @override
  String toString() => 'Transient($reason)';
}

/// Finds the real album cover of a song known only from a video: iTunes
/// Search first, then MusicBrainz and the Cover Art Archive. Matches are
/// strict (same normalised artist and title), results are cached with an
/// expiry, failures included.
class CoverLookup {
  CoverLookup({
    http.Client? client,
    CoverLookupStore? store,
    PoliteRateLimiter? itunesLimiter,
    PoliteRateLimiter? musicBrainzLimiter,
    DateTime Function()? now,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client(),
       store = store ?? MemoryCoverLookupStore(),
       _itunes = itunesLimiter ?? PoliteRateLimiter(const Duration(seconds: 3)),
       _musicBrainz =
           musicBrainzLimiter ?? PoliteRateLimiter(const Duration(seconds: 1)),
       _now = now ?? DateTime.now;

  /// Asked by MusicBrainz: an application name, version and contact.
  static const userAgent = 'Breeze/2.0 (github.com/orikami-dev/breeze)';

  final http.Client _client;
  final CoverLookupStore store;
  final PoliteRateLimiter _itunes;
  final PoliteRateLimiter _musicBrainz;
  final DateTime Function() _now;
  final Duration timeout;

  final _inFlight = HashMap<String, Future<String?>>();

  /// Cache key of a song: normalised artist and title.
  static String keyFor(String artist, String title) {
    final track = cleanTrackTitle(title, artist: artist);
    return '${normalizeForMatch(track.artist)}|${matchTitleKey(track.title)}';
  }

  /// A fresh cached result, or null when it must be looked up.
  CoverLookupResult? cached(String artist, String title) {
    final result = store.read(keyFor(artist, title));
    if (result == null || !result.isFresh(_now())) return null;
    return result;
  }

  /// The cover address, from the cache or the services. Null when none
  /// matches strictly, or the services cannot be reached.
  Future<String?> find(String artist, String title) {
    final track = cleanTrackTitle(title, artist: artist);
    final cleanArtist = track.artist;
    final cleanTitle = track.title;
    if (normalizeForMatch(cleanArtist).isEmpty ||
        matchTitleKey(cleanTitle).length < 2) {
      return Future.value();
    }
    final key = keyFor(artist, title);
    final known = store.read(key);
    if (known != null && known.isFresh(_now())) return Future.value(known.url);
    return _inFlight.putIfAbsent(key, () async {
      try {
        return await _lookUp(key, cleanArtist, cleanTitle);
      } finally {
        unawaited(_inFlight.remove(key));
      }
    });
  }

  Future<String?> _lookUp(String key, String artist, String title) async {
    var failed = false;
    for (final service in [_fromItunes, _fromMusicBrainz]) {
      try {
        final url = await service(artist, title);
        if (url != null) {
          final source = service == _fromItunes ? 'itunes' : 'musicbrainz';
          await store.write(
            key,
            CoverLookupResult(url: url, at: _now(), source: source),
          );
          return url;
        }
      } on RateLimitFull {
        // Too busy: nothing is stored, the song asks again when shown.
        return null;
      } catch (_) {
        failed = true;
      }
    }
    await store.write(
      key,
      CoverLookupResult.none(at: _now(), source: failed ? 'error' : null),
    );
    return null;
  }

  Future<Object?> _getJson(
    PoliteRateLimiter limiter,
    Uri uri, {
    Map<String, String> headers = const {},
    bool notFoundIsNull = false,
  }) => limiter.run(() async {
    final response = await _client
        .get(uri, headers: {'Accept': 'application/json', ...headers})
        .timeout(timeout);
    if (notFoundIsNull && response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw _Transient('HTTP ${response.statusCode}');
    }
    if (response.bodyBytes.length > 2 * 1024 * 1024) {
      throw const _Transient('response too large');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const _Transient('invalid JSON');
    }
  });

  Future<String?> _fromItunes(String artist, String title) async {
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': '$artist $title',
      'media': 'music',
      'entity': 'song',
      'limit': '15',
    });
    final body = await _getJson(_itunes, uri);
    if (body is! Map || body['results'] is! List) return null;
    final results = (body['results'] as List).whereType<Map>().toList()
      // Compilations last: their covers are not the song's album.
      ..sort((a, b) {
        int rank(Map r) =>
            (r['collectionArtistName']?.toString() ?? '').toLowerCase() ==
                'various artists'
            ? 1
            : 0;
        return rank(a) - rank(b);
      });
    for (final result in results) {
      final gotArtist = result['artistName'];
      final gotTitle = result['trackName'];
      final art = result['artworkUrl100'];
      if (gotArtist is! String || gotTitle is! String || art is! String) {
        continue;
      }
      if (!coverMatches(
        wantArtist: artist,
        wantTitle: title,
        gotArtist: gotArtist,
        gotTitle: gotTitle,
      )) {
        continue;
      }
      final url = resizeAppleArtwork(art, 600);
      if (_safeImageUrl(url)) return url;
    }
    return null;
  }

  Future<String?> _fromMusicBrainz(String artist, String title) async {
    String quoted(String s) =>
        '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
    final uri = Uri.https('musicbrainz.org', '/ws/2/recording', {
      'query': 'recording:${quoted(title)} AND artist:${quoted(artist)}',
      'fmt': 'json',
      'limit': '10',
    });
    final body = await _getJson(
      _musicBrainz,
      uri,
      headers: {'User-Agent': userAgent},
    );
    if (body is! Map || body['recordings'] is! List) return null;

    final groups = <String>[];
    for (final recording in (body['recordings'] as List).whereType<Map>()) {
      final gotTitle = recording['title'];
      final credits = recording['artist-credit'];
      if (gotTitle is! String || credits is! List) continue;
      final gotArtist = credits
          .whereType<Map>()
          .map((c) => '${c['name'] ?? ''}${c['joinphrase'] ?? ''}')
          .join();
      if (!coverMatches(
        wantArtist: artist,
        wantTitle: title,
        gotArtist: gotArtist,
        gotTitle: gotTitle,
      )) {
        continue;
      }
      final releases = recording['releases'];
      if (releases is! List) continue;
      final ranked = releases.whereType<Map>().toList()
        ..sort((a, b) => _releaseRank(a) - _releaseRank(b));
      for (final release in ranked) {
        final group = release['release-group'];
        final id = group is Map ? group['id'] : null;
        if (id is String && _mbid.hasMatch(id) && !groups.contains(id)) {
          groups.add(id);
        }
      }
      if (groups.length >= 3) break;
    }

    for (final id in groups.take(3)) {
      final art = await _getJson(
        _musicBrainz,
        Uri.https('coverartarchive.org', '/release-group/$id'),
        headers: {'User-Agent': userAgent},
        notFoundIsNull: true,
      );
      if (art is! Map || art['images'] is! List) continue;
      for (final image in (art['images'] as List).whereType<Map>()) {
        if (image['front'] != true) continue;
        final thumbs = image['thumbnails'];
        final candidate = thumbs is Map
            ? (thumbs['500'] ?? thumbs['large'] ?? image['image'])
            : image['image'];
        if (candidate is! String) continue;
        final url = candidate.replaceFirst(RegExp('^http:'), 'https:');
        if (_safeImageUrl(url)) return url;
      }
    }
    return null;
  }

  static int _releaseRank(Map release) {
    final group = release['release-group'];
    final type = group is Map ? group['primary-type'] : null;
    final secondary = group is Map ? group['secondary-types'] : null;
    var rank = 0;
    if (release['status'] != 'Official') rank += 4;
    if (type != 'Album' && type != 'Single' && type != 'EP') rank += 2;
    if (secondary is List && secondary.isNotEmpty) rank += 1;
    return rank;
  }
}

final _mbid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// HTTPS on a known artwork host only.
bool _safeImageUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
  final host = uri.host.toLowerCase();
  return host.endsWith('.mzstatic.com') ||
      host == 'coverartarchive.org' ||
      host == 'archive.org' ||
      host.endsWith('.archive.org');
}

final _remaster = RegExp(
  r'[(\[]?\s*(?:\d{4}\s+)?(?:digital(?:ly)?\s+)?remaster(?:ed)?'
  r'(?:\s+(?:version|edition|\d{4}))*\s*[)\]]?',
  caseSensitive: false,
);

/// Title key for matching: cleaned, guests and remaster notes removed,
/// normalised. "Live" and "Remix" stay: they are other recordings, with
/// other covers.
String matchTitleKey(String title) {
  final cleaned = cleanTrackTitle(title).title.replaceAll(_remaster, ' ');
  return normalizeForMatch(cleaned.replaceAll(RegExp(r'\s+-\s*$'), ''));
}

/// Strict match: same title key, and the wanted main artist is the found
/// artist or one of the found artists ("A & B", "A, B").
bool coverMatches({
  required String wantArtist,
  required String wantTitle,
  required String gotArtist,
  required String gotTitle,
}) {
  final wantKey = matchTitleKey(wantTitle);
  if (wantKey.isEmpty || wantKey != matchTitleKey(gotTitle)) return false;
  final wantNames = splitArtistNames(cleanArtistName(wantArtist));
  if (wantNames.isEmpty) return false;
  final wantMain = normalizeForMatch(wantNames.first);
  final wantFull = normalizeForMatch(cleanArtistName(wantArtist));
  final got = cleanTrackTitle('x', artist: gotArtist);
  final gotNames = {
    normalizeForMatch(gotArtist),
    normalizeForMatch(got.artist),
    for (final name in splitArtistNames(got.artist)) normalizeForMatch(name),
    for (final name in got.featured) normalizeForMatch(name),
  };
  return gotNames.contains(wantFull) || gotNames.contains(wantMain);
}
