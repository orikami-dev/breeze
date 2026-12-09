/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/catalogues/catalogue_cache.dart';
import 'package:musify/ongaku/catalogues/catalogue_http.dart';
import 'package:musify/ongaku/catalogues/catalogue_keys.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';

/// Jamendo's API v3.0 (https://developer.jamendo.com/v3.0). Every request
/// needs a `client_id`: each user enters their own in Settings > Sources >
/// Musique libre ([CatalogueKeys]). Without one Jamendo is hidden.
///
/// Its terms (devportal.jamendo.com/api_terms_of_use, clause 4): credit
/// the artists, credit Jamendo as the provider, and link each track,
/// album and artist to its page on jamendo.com. The free plan is for
/// non-commercial apps, 35,000 requests a month: answers are cached.
const jamendoApiHost = 'api.jamendo.com';

/// `https://api.jamendo.com/v3.0/<path>/?client_id=...&format=json&...`.
Uri jamendoUri(
  String path,
  Map<String, String> query, {
  required String clientId,
}) => Uri.https(jamendoApiHost, '/v3.0/$path/', {
  'client_id': clientId,
  'format': 'json',
  ...query,
});

/// Jamendo's streams and pictures live on its own servers.
bool isJamendoHost(String host) =>
    host == 'jamendo.com' || host.endsWith('.jamendo.com');

/// An address on Jamendo's servers, https (an `http:` one of Jamendo is
/// upgraded), or null.
String? _jamendoUrl(Object? value) {
  var text = value is String ? value.trim() : null;
  if (text != null && text.startsWith('http://')) {
    final host = Uri.tryParse(text)?.host ?? '';
    if (isJamendoHost(host)) text = 'https://${text.substring(7)}';
  }
  final url = catalogueImage(text);
  if (url == null) return null;
  return isJamendoHost(Uri.parse(url).host) ? url : null;
}

/// The `results` of a Jamendo answer; a [CatalogueException] when its
/// `headers.status` is not `success` (bad client id, quota reached).
List<Object?> jamendoResults(Object? json) {
  if (json is Map) {
    final headers = json['headers'];
    if (headers is Map && headers['status'] != 'success') {
      throw CatalogueException('Jamendo error ${headers['code']}');
    }
  }
  return catalogueList(json, 'results');
}

/// A Jamendo track, or null. Its stream is the `audio` field, as the API
/// terms say; the track needs one to be kept.
CatalogueTrack? jamendoTrackFromJson(Object? json) {
  if (json is! Map) return null;
  final id = catalogueId(json['id']);
  final title = catalogueText(json['name']);
  if (id == null || title == null) return null;
  if (_jamendoUrl(json['audio']) == null) return null;
  final image = _jamendoUrl(json['image']) ?? _jamendoUrl(json['album_image']);
  final position = json['position'];
  return CatalogueTrack(
    catalogue: FreeCatalogue.jamendo,
    id: id,
    title: title,
    artist: catalogueText(json['artist_name']) ?? '',
    artistId: catalogueId(json['artist_id']),
    album: catalogueText(json['album_name']),
    albumId: catalogueId(json['album_id']),
    duration: catalogueSeconds(json['duration']),
    image: image,
    pageUrl: _jamendoUrl(json['shareurl']),
    license: catalogueImage(json['license_ccurl']),
    position: position is int ? position : int.tryParse('${position ?? ''}'),
  );
}

/// The stream address of a Jamendo track answer (its `audio` field).
String? jamendoAudioFromJson(Object? json) =>
    json is Map ? _jamendoUrl(json['audio']) : null;

CatalogueCollection? _collection(Object? json, CatalogueCollectionKind kind) {
  if (json is! Map) return null;
  final id = catalogueId(json['id']);
  final name = catalogueText(json['name']);
  if (id == null || name == null) return null;
  return CatalogueCollection(
    catalogue: FreeCatalogue.jamendo,
    kind: kind,
    id: id,
    title: name,
    subtitle: kind == CatalogueCollectionKind.album
        ? catalogueText(json['artist_name'])
        : null,
    image: _jamendoUrl(json['image']),
    pageUrl: _jamendoUrl(json['shareurl']),
  );
}

CatalogueCollection? jamendoAlbumFromJson(Object? json) =>
    _collection(json, CatalogueCollectionKind.album);

CatalogueCollection? jamendoArtistFromJson(Object? json) =>
    _collection(json, CatalogueCollectionKind.artist);

List<T> _parse<T>(Object? json, T? Function(Object?) parse, int limit) {
  final out = <T>[];
  for (final item in jamendoResults(json)) {
    final parsed = parse(item);
    if (parsed != null) out.add(parsed);
    if (out.length >= limit) break;
  }
  return out;
}

List<CatalogueTrack> parseJamendoTracks(Object? json, {int limit = 200}) =>
    _parse(json, jamendoTrackFromJson, limit);

List<CatalogueCollection> parseJamendoAlbums(Object? json, {int limit = 50}) =>
    _parse(json, jamendoAlbumFromJson, limit);

List<CatalogueCollection> parseJamendoArtists(Object? json, {int limit = 50}) =>
    _parse(json, jamendoArtistFromJson, limit);

/// Client of the Jamendo API: search, popular tracks and albums, an
/// album's or artist's tracks, a track's stream. Validated and cached.
class JamendoClient extends CatalogueHttp {
  JamendoClient({
    super.client,
    super.cache,
    super.clock,
    super.requestTimeout,
    this._clientId,
  });

  static JamendoClient shared = JamendoClient(cache: HiveCatalogueCache());

  /// Tests give a fixed one; the app reads the user's at each request.
  final String? _clientId;

  String get clientId => _clientId ?? CatalogueKeys.jamendoClientId;

  bool get configured => clientId.isNotEmpty;

  @override
  String get logName => 'Jamendo';

  // Long: the free plan allows 35,000 requests a month for every user.
  static const _searchTtl = Duration(hours: 12);
  static const _listTtl = Duration(hours: 12);

  Uri uri(String path, Map<String, String> query) =>
      jamendoUri(path, query, clientId: clientId);

  static const _trackQuery = {
    'audioformat': 'mp32',
    'imagesize': '300',
    'include': 'licenses',
  };

  Future<List<T>> _guard<T>(Future<List<T>> Function() run) {
    if (!configured) {
      return Future.error(const CatalogueException('no client id'));
    }
    return run();
  }

  Future<List<CatalogueTrack>> _tracks(
    String key,
    Duration ttl,
    Map<String, String> query, {
    int limit = 200,
  }) => _guard(
    () => cachedList(
      'jamendo:$key',
      ttl,
      () async => parseJamendoTracks(
        await getJson(uri('tracks', {..._trackQuery, ...query})),
        limit: limit,
      ),
      toJson: (t) => t.toJson(),
      fromJson: CatalogueTrack.fromJson,
    ),
  );

  Future<List<CatalogueCollection>> _collections(
    String key,
    String path,
    Map<String, String> query,
    List<CatalogueCollection> Function(Object?) parse,
  ) => _guard(
    () => cachedList(
      'jamendo:$key',
      _searchTtl,
      () async => parse(await getJson(uri(path, query))),
      toJson: (c) => c.toJson(),
      fromJson: CatalogueCollection.fromJson,
    ),
  );

  /// The most listened tracks of the week.
  Future<List<CatalogueTrack>> popularTracks({int limit = 50}) => _tracks(
    'popular',
    _listTtl,
    {'order': 'popularity_week', 'limit': '$limit'},
    limit: limit,
  );

  /// The most listened albums of the week.
  Future<List<CatalogueCollection>> popularAlbums({int limit = 20}) =>
      _collections('popularAlbums', 'albums', {
        'order': 'popularity_week',
        'limit': '$limit',
        'imagesize': '300',
      }, (json) => parseJamendoAlbums(json, limit: limit));

  Future<List<CatalogueTrack>> searchTracks(String query, {int limit = 20}) =>
      _tracks('tracks:${query.toLowerCase()}', _searchTtl, {
        'search': query,
        'limit': '$limit',
      }, limit: limit);

  Future<List<CatalogueCollection>> searchAlbums(
    String query, {
    int limit = 10,
  }) => _collections('albums:${query.toLowerCase()}', 'albums', {
    'namesearch': query,
    'limit': '$limit',
    'imagesize': '300',
  }, (json) => parseJamendoAlbums(json, limit: limit));

  Future<List<CatalogueCollection>> searchArtists(
    String query, {
    int limit = 10,
  }) => _collections('artists:${query.toLowerCase()}', 'artists', {
    'namesearch': query,
    'limit': '$limit',
    'imagesize': '300',
  }, (json) => parseJamendoArtists(json, limit: limit));

  /// An album's tracks, in album order.
  Future<List<CatalogueTrack>> albumTracks(String albumId) async {
    final tracks = await _tracks('album:$albumId', _listTtl, {
      'album_id': albumId,
      'limit': '200',
    });
    return [...tracks]
      ..sort((a, b) => (a.position ?? 999).compareTo(b.position ?? 999));
  }

  /// An artist's most listened tracks.
  Future<List<CatalogueTrack>> artistTracks(String artistId) => _tracks(
    'artist:$artistId',
    _listTtl,
    {'artist_id': artistId, 'order': 'popularity_total', 'limit': '100'},
  );

  /// The stream address of one track (its `audio` field), or null.
  Future<String?> trackAudio(String trackId) async {
    if (!configured || catalogueId(trackId) == null) return null;
    final json = await getJson(uri('tracks', {..._trackQuery, 'id': trackId}));
    final results = jamendoResults(json);
    return results.isEmpty ? null : jamendoAudioFromJson(results.first);
  }

  Future<CatalogueSearchResult> search(String query) async {
    final q = query.trim();
    if (q.isEmpty || !configured) return CatalogueSearchResult.empty;
    Future<List<T>> safe<T>(Future<List<T>> future) =>
        future.catchError((Object _) => <T>[]);
    final results = await Future.wait<Object>([
      safe(searchTracks(q)),
      safe(searchArtists(q)),
      safe(searchAlbums(q)),
    ]);
    return CatalogueSearchResult(
      tracks: results[0] as List<CatalogueTrack>,
      artists: results[1] as List<CatalogueCollection>,
      albums: results[2] as List<CatalogueCollection>,
    );
  }

  /// Checks [clientId] with one small request (one track). Nothing cached.
  Future<JamendoIdCheck> checkClientId(String clientId) async {
    final clean = cleanJamendoClientId(clientId);
    if (clean == null) return JamendoIdCheck.invalid;
    final Object? json;
    try {
      json = await getJson(
        jamendoUri('tracks', const {'limit': '1'}, clientId: clean),
      );
    } on CatalogueException catch (e) {
      // Never the id itself in the logs.
      logger.log('Jamendo: client id check failed (${e.message})');
      return e.message == 'status 401' || e.message == 'status 403'
          ? JamendoIdCheck.refused
          : JamendoIdCheck.network;
    }
    final headers = json is Map ? json['headers'] : null;
    if (headers is! Map) return JamendoIdCheck.network;
    if (headers['status'] == 'success' &&
        json is Map &&
        json['results'] is List) {
      return JamendoIdCheck.ok;
    }
    final code = headers['code'];
    logger.log('Jamendo: client id check answered $code');
    return switch (code is int ? code : int.tryParse('$code')) {
      5 || 11 => JamendoIdCheck.refused,
      6 => JamendoIdCheck.busy,
      _ => JamendoIdCheck.network,
    };
  }
}

/// Outcome of [JamendoClient.checkClientId].
enum JamendoIdCheck {
  /// Jamendo answered with it.
  ok,

  /// Not shaped like a client id (nothing was sent).
  invalid,

  /// Jamendo does not know it, or suspended it.
  refused,

  /// Too many requests for now.
  busy,

  /// No answer (offline, timeout, unexpected answer).
  network,
}
