/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/catalogues/catalogue_cache.dart';
import 'package:musify/ongaku/catalogues/catalogue_http.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';

/// Audius' public API (https://docs.audius.co/api). Reading and streaming
/// need no account; an API key only raises the rate limit (free plan: 10
/// requests a second, 500,000 a month), so it is optional:
/// `--dart-define=AUDIUS_API_KEY=...`. Users are not asked for one (checked
/// 2026-12: read-only calls work without; one person's listening stays far
/// below the limit).
const audiusApiHost = 'api.audius.co';

/// Sent as `app_name` on every request, as Audius asks apps to.
const audiusAppName = 'Breeze';

const audiusApiKey = String.fromEnvironment('AUDIUS_API_KEY');

/// Audius genres offered as chips on the Audius page (the API's own
/// names), with their French and English labels in the strings.
const audiusGenres = [
  'Electronic',
  'Hip-Hop/Rap',
  'Pop',
  'Alternative',
  'R&B/Soul',
  'Rock',
  'Lo-Fi',
  'House',
  'Ambient',
  'Jazz',
  'Latin',
  'Classical',
];

/// The query parameters every Audius request carries.
Map<String, String> audiusBaseQuery({String apiKey = audiusApiKey}) => {
  'app_name': audiusAppName,
  if (apiKey.isNotEmpty) 'api_key': apiKey,
};

/// `https://api.audius.co/v1/<path>?app_name=Breeze&...`.
Uri audiusUri(
  String path, [
  Map<String, String> query = const {},
  String apiKey = audiusApiKey,
]) => Uri.https(audiusApiHost, '/v1/$path', {
  ...query,
  ...audiusBaseQuery(apiKey: apiKey),
});

/// The stream of a track: the API answers with a redirect to a content
/// node, which just_audio follows. Built without a request, so a saved
/// song plays without asking the API first; [audiusTrackFromJson] already
/// left out the tracks that cannot stream freely.
String audiusStreamUrl(String trackId, {String apiKey = audiusApiKey}) =>
    audiusUri('tracks/$trackId/stream', const {}, apiKey).toString();

/// True when a track (or playlist) is behind a purchase, a token, a follow
/// or any other gate, or otherwise not freely streamable. Those are never
/// shown: Breeze does not unlock them.
bool audiusIsGated(Map json) {
  if (json['is_stream_gated'] == true) return true;
  final conditions = json['stream_conditions'];
  if (conditions is Map && conditions.isNotEmpty) return true;
  if (conditions != null && conditions is! Map) return true;
  final access = json['access'];
  if (access is Map && access['stream'] == false) return true;
  if (json['is_streamable'] == false) return true;
  final keys = json['allowed_api_keys'];
  if (keys is List && keys.isNotEmpty) return true;
  final authorities = json['access_authorities'];
  if (authorities is List && authorities.isNotEmpty) return true;
  if (json['is_delete'] == true || json['is_available'] == false) return true;
  if (json['is_unlisted'] == true || json['is_private'] == true) return true;
  return false;
}

/// Small, medium and large pictures of an Audius `artwork` or
/// `profile_picture` object (`150x150`, `480x480`, `1000x1000`).
(String?, String?, String?) audiusArtwork(Object? json) {
  if (json is! Map) return (null, null, null);
  return (
    catalogueImage(json['150x150']),
    catalogueImage(json['480x480']),
    catalogueImage(json['1000x1000']),
  );
}

String? _page(Object? permalink) {
  if (permalink is! String || !permalink.startsWith('/')) return null;
  return catalogueImage('https://audius.co$permalink');
}

/// A track of an Audius answer, or null (gated, missing fields).
CatalogueTrack? audiusTrackFromJson(Object? json) {
  if (json is! Map || audiusIsGated(json)) return null;
  final id = catalogueId(json['id']);
  final title = catalogueText(json['title']);
  if (id == null || title == null) return null;
  final user = json['user'];
  final userMap = user is Map ? user : const {};
  if (userMap['is_deactivated'] == true) return null;
  final (small, medium, large) = audiusArtwork(json['artwork']);
  return CatalogueTrack(
    catalogue: FreeCatalogue.audius,
    id: id,
    title: title,
    artist:
        catalogueText(userMap['name']) ??
        catalogueText(userMap['handle']) ??
        '',
    artistId: catalogueId(userMap['id']),
    duration: catalogueSeconds(json['duration']),
    smallImage: small,
    image: medium,
    largeImage: large,
    pageUrl: _page(json['permalink']),
  );
}

/// An Audius artist (user), or null.
CatalogueCollection? audiusArtistFromJson(Object? json) {
  if (json is! Map) return null;
  if (json['is_deactivated'] == true || json['is_available'] == false) {
    return null;
  }
  final id = catalogueId(json['id']);
  final name = catalogueText(json['name']) ?? catalogueText(json['handle']);
  if (id == null || name == null) return null;
  final (small, medium, _) = audiusArtwork(json['profile_picture']);
  final handle = json['handle'];
  return CatalogueCollection(
    catalogue: FreeCatalogue.audius,
    kind: CatalogueCollectionKind.artist,
    id: id,
    title: name,
    image: medium ?? small,
    pageUrl: handle is String && catalogueId(handle) != null
        ? 'https://audius.co/$handle'
        : null,
    trackCount: catalogueCount(json['track_count']),
  );
}

/// An Audius playlist or album, or null (gated, private, empty).
CatalogueCollection? audiusPlaylistFromJson(Object? json) {
  if (json is! Map || audiusIsGated(json)) return null;
  final id = catalogueId(json['id']);
  final name = catalogueText(json['playlist_name']);
  if (id == null || name == null) return null;
  final count = catalogueCount(json['track_count']);
  if (count == 0) return null;
  final user = json['user'];
  final (small, medium, _) = audiusArtwork(json['artwork']);
  return CatalogueCollection(
    catalogue: FreeCatalogue.audius,
    kind: json['is_album'] == true
        ? CatalogueCollectionKind.album
        : CatalogueCollectionKind.playlist,
    id: id,
    title: name,
    subtitle: user is Map ? catalogueText(user['name']) : null,
    image: medium ?? small,
    pageUrl: _page(json['permalink']),
    trackCount: count,
  );
}

List<T> _parse<T>(Object? json, T? Function(Object?) parse, int limit) {
  final out = <T>[];
  final seen = <Object>{};
  for (final item in catalogueList(json, 'data')) {
    final parsed = parse(item);
    if (parsed == null) continue;
    final key = switch (parsed) {
      CatalogueTrack(:final id) => id,
      CatalogueCollection(:final id) => id,
      _ => parsed,
    };
    if (!seen.add(key)) continue;
    out.add(parsed);
    if (out.length >= limit) break;
  }
  return out;
}

/// Audius tracks of a `{"data": [...]}` answer, gated ones left out.
List<CatalogueTrack> parseAudiusTracks(Object? json, {int limit = 100}) =>
    _parse(json, audiusTrackFromJson, limit);

List<CatalogueCollection> parseAudiusArtists(Object? json, {int limit = 50}) =>
    _parse(json, audiusArtistFromJson, limit);

List<CatalogueCollection> parseAudiusPlaylists(
  Object? json, {
  int limit = 50,
}) => _parse(json, audiusPlaylistFromJson, limit);

/// Client of the Audius API: search, trending, an artist's tracks, a
/// playlist's tracks. Everything validated and cached.
class AudiusClient extends CatalogueHttp {
  AudiusClient({
    super.client,
    super.cache,
    super.clock,
    super.requestTimeout,
    this.apiKey = audiusApiKey,
  });

  static AudiusClient shared = AudiusClient(cache: HiveCatalogueCache());

  final String apiKey;

  @override
  String get logName => 'Audius';

  static const _searchTtl = Duration(hours: 6);
  static const _listTtl = Duration(hours: 3);

  Uri uri(String path, [Map<String, String> query = const {}]) =>
      audiusUri(path, query, apiKey);

  Future<List<CatalogueTrack>> _tracks(
    String key,
    Duration ttl,
    Uri uri, {
    int limit = 100,
  }) => cachedList(
    'audius:$key',
    ttl,
    () async => parseAudiusTracks(await getJson(uri), limit: limit),
    toJson: (t) => t.toJson(),
    fromJson: CatalogueTrack.fromJson,
  );

  Future<List<CatalogueCollection>> _collections(
    String key,
    Duration ttl,
    Uri uri,
    List<CatalogueCollection> Function(Object?) parse,
  ) => cachedList(
    'audius:$key',
    ttl,
    () async => parse(await getJson(uri)),
    toJson: (c) => c.toJson(),
    fromJson: CatalogueCollection.fromJson,
  );

  /// Trending tracks of the week, of one [genre] (an [audiusGenres] name)
  /// or all.
  Future<List<CatalogueTrack>> trending({String? genre, int limit = 50}) =>
      _tracks(
        'trending:${genre ?? ''}',
        _listTtl,
        uri('tracks/trending', {
          'time': 'week',
          'limit': '$limit',
          'genre': ?genre,
        }),
        limit: limit,
      );

  Future<List<CatalogueTrack>> searchTracks(String query, {int limit = 20}) =>
      _tracks(
        'tracks:${query.toLowerCase()}',
        _searchTtl,
        uri('tracks/search', {'query': query, 'limit': '$limit'}),
        limit: limit,
      );

  Future<List<CatalogueCollection>> searchArtists(
    String query, {
    int limit = 10,
  }) => _collections(
    'users:${query.toLowerCase()}',
    _searchTtl,
    uri('users/search', {'query': query, 'limit': '$limit'}),
    (json) => parseAudiusArtists(json, limit: limit),
  );

  /// Playlists and albums (albums carry [CatalogueCollectionKind.album]).
  Future<List<CatalogueCollection>> searchPlaylists(
    String query, {
    int limit = 10,
  }) => _collections(
    'playlists:${query.toLowerCase()}',
    _searchTtl,
    uri('playlists/search', {'query': query, 'limit': '$limit'}),
    (json) => parseAudiusPlaylists(json, limit: limit),
  );

  /// An artist's tracks.
  Future<List<CatalogueTrack>> artistTracks(String userId) => _tracks(
    'user:$userId',
    _listTtl,
    uri('users/$userId/tracks', {'limit': '100'}),
  );

  /// A playlist's or album's tracks, in order.
  Future<List<CatalogueTrack>> playlistTracks(String playlistId) => _tracks(
    'playlist:$playlistId',
    _listTtl,
    uri('playlists/$playlistId/tracks'),
    limit: 500,
  );

  /// Tracks, artists, playlists and albums matching [query].
  Future<CatalogueSearchResult> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return CatalogueSearchResult.empty;
    Future<List<T>> safe<T>(Future<List<T>> future) =>
        future.catchError((Object _) => <T>[]);
    final results = await Future.wait<Object>([
      safe(searchTracks(q)),
      safe(searchArtists(q)),
      safe(searchPlaylists(q)),
    ]);
    final collections = results[2] as List<CatalogueCollection>;
    return CatalogueSearchResult(
      tracks: results[0] as List<CatalogueTrack>,
      artists: results[1] as List<CatalogueCollection>,
      albums: [
        for (final c in collections)
          if (c.kind == CatalogueCollectionKind.album) c,
      ],
      playlists: [
        for (final c in collections)
          if (c.kind == CatalogueCollectionKind.playlist) c,
      ],
    );
  }
}
