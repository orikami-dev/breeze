/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.2: songs played from SoundCloud (`src:soundcloud:<track id>`),
/// for the songs of an imported SoundCloud playlist that YouTube does not
/// have. Only what SoundCloud plays in full to anyone, without a key: a
/// song it gives as a 30 second extract, a blocked one or an encrypted
/// stream is left out.
///
/// SoundCloud has no public key for apps any more: like its own site,
/// the app reads the site's key from the site's scripts, and reads it
/// again when SoundCloud changes it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/sources/ondea_source.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// The `<source>` of SoundCloud songs.
const soundCloudSourceId = 'soundcloud';

const _userAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0 Safari/537.36';

/// The addresses of the site's scripts named by a SoundCloud [page].
List<String> soundCloudScripts(String page) =>
    RegExp(r'<script[^>]+src="(https://a-v2\.sndcdn\.com/assets/[^"]+\.js)"')
        .allMatches(page)
        .map((m) => m.group(1)!)
        .toList();

/// The site's key found in one of its scripts, or null.
String? soundCloudClientIdIn(String script) =>
    RegExp(r'client_id\s*[:=]\s*"?([A-Za-z0-9]{20,40})')
        .firstMatch(script)
        ?.group(1);

/// Whether SoundCloud plays [track] (a track object of its API) in full
/// to anyone.
bool soundCloudPlaysInFull(Map track) {
  if (track['streamable'] == false) return false;
  final policy = track['policy']?.toString().toUpperCase();
  if (policy == 'BLOCK' || policy == 'SNIP') return false;
  return soundCloudStreams(track).isNotEmpty;
}

/// The addresses to ask for [track]'s stream, the best first: plain
/// streams only (never an encrypted one, never an extract), the standard
/// quality before the low one, a single file before a stream in pieces.
List<Uri> soundCloudStreams(Map track) {
  final media = track['media'];
  final list = media is Map ? media['transcodings'] : null;
  if (list is! List) return const [];
  final found = <({Uri uri, int rank})>[];
  for (final item in list.whereType<Map>()) {
    if (item['snipped'] == true) continue;
    final format = item['format'];
    final protocol = format is Map ? format['protocol']?.toString() : null;
    if (protocol != 'progressive' && protocol != 'hls') continue;
    final uri = Uri.tryParse(item['url']?.toString() ?? '');
    if (uri == null ||
        !uri.isScheme('https') ||
        uri.host != 'api-v2.soundcloud.com') {
      continue;
    }
    final quality = item['quality']?.toString();
    found.add((
      uri: uri,
      rank:
          (quality == 'hq' || quality == 'sq' ? 0 : 2) +
          (protocol == 'progressive' ? 0 : 1),
    ));
  }
  found.sort((a, b) => a.rank.compareTo(b.rank));
  return [for (final entry in found) entry.uri];
}

/// The artist line of a song's row: says when it plays from SoundCloud.
String soundCloudArtistLine(Object? song, String artist) {
  if (song is! Map || song['source'] != soundCloudSourceId) return artist;
  return artist.isEmpty ? 'SoundCloud' : '$artist • SoundCloud';
}

/// Musify's song map for a SoundCloud [track], or null when it has no id
/// or title or is not played in full (see [soundCloudPlaysInFull]).
Map<String, dynamic>? soundCloudSong(Map track) {
  final id = track['id'];
  final title = track['title']?.toString().trim() ?? '';
  if (id is! int || title.isEmpty || !soundCloudPlaysInFull(track)) {
    return null;
  }
  final meta = track['publisher_metadata'];
  final user = track['user'];
  final artist =
      (meta is Map ? meta['artist']?.toString() : null)?.trim() ??
      (user is Map ? user['username']?.toString() : null)?.trim() ??
      '';
  final art =
      track['artwork_url']?.toString() ??
      (user is Map ? user['avatar_url']?.toString() : null) ??
      '';
  String sized(String size) => art.replaceFirst('-large.', '-$size.');
  final milliseconds = track['full_duration'] ?? track['duration'];
  final page = Uri.tryParse(track['permalink_url']?.toString() ?? '');
  final songId = ondeaSourceSongId(soundCloudSourceId, '$id');
  return {
    'id': songId,
    'ytid': songId,
    'source': soundCloudSourceId,
    'title': title,
    'artist': artist,
    'image': sized('t500x500'),
    'lowResImage': art,
    'highResImage': sized('t500x500'),
    if (milliseconds is int) 'duration': milliseconds ~/ 1000,
    if (page != null && page.isScheme('https') && page.host == 'soundcloud.com')
      'sourceUrl': page.toString(),
    'isLive': false,
  };
}

/// Talks to SoundCloud the way its site does.
class SoundCloudClient {
  SoundCloudClient({
    http.Client? client,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 10),
    this.keyLife = const Duration(hours: 12),
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  static final shared = SoundCloudClient();

  final http.Client _client;
  final DateTime Function() _clock;
  final Duration timeout;

  /// How long the site's key is kept before it is read again.
  final Duration keyLife;

  String? _key;
  DateTime? _keyAt;
  Future<String?>? _reading;

  /// The kinds of stream (the end of their address: `abr_sq`...) that
  /// SoundCloud lists but does not give: asked last from then on.
  final _notGiven = <String>{};

  Future<http.Response?> _get(Uri uri) async {
    if (!uri.isScheme('https')) return null;
    try {
      final response = await _client
          .get(uri, headers: const {'User-Agent': _userAgent})
          .timeout(timeout);
      if (response.bodyBytes.length > 8 * 1024 * 1024) return null;
      return response;
    } on Exception catch (e) {
      logger.log('SoundCloud: request failed (${e.runtimeType})');
      return null;
    }
  }

  /// The site's key: the one kept, or read from the scripts of [page]
  /// (the site's home page when not given).
  Future<String?> clientId({bool fresh = false, String? page}) {
    final at = _keyAt;
    if (!fresh &&
        _key != null &&
        at != null &&
        _clock().difference(at) < keyLife) {
      return Future.value(_key);
    }
    return _reading ??= _readKey(page).whenComplete(() => _reading = null);
  }

  Future<String?> _readKey(String? page) async {
    var html = page;
    if (html == null) {
      final home = await _get(Uri.https('soundcloud.com', '/'));
      if (home == null || home.statusCode != 200) return _key;
      html = utf8.decode(home.bodyBytes, allowMalformed: true);
    }
    // The key is usually in the last scripts.
    for (final src in soundCloudScripts(html).reversed) {
      final script = await _get(Uri.parse(src));
      if (script == null || script.statusCode != 200) continue;
      final key = soundCloudClientIdIn(script.body);
      if (key != null) {
        _key = key;
        _keyAt = _clock();
        return key;
      }
    }
    return _key;
  }

  /// An API answer as JSON; the key is read again once when SoundCloud
  /// refuses the one kept.
  Future<Object?> _api(Uri Function(String key) address) async {
    for (final fresh in [false, true]) {
      final key = await clientId(fresh: fresh);
      if (key == null) return null;
      final response = await _get(address(key));
      if (response == null) return null;
      if (response.statusCode == 401 || response.statusCode == 403) continue;
      if (response.statusCode != 200) return null;
      try {
        return jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  /// The track [id] as SoundCloud describes it, or null.
  Future<Map?> track(String id) async {
    if (!RegExp(r'^\d{1,20}$').hasMatch(id)) return null;
    final answer = await _api(
      (key) =>
          Uri.https('api-v2.soundcloud.com', '/tracks/$id', {'client_id': key}),
    );
    return answer is Map ? answer : null;
  }

  /// An address that plays the track [id] now (it expires), or null when
  /// SoundCloud does not play it in full.
  Future<String?> streamUrl(String id) async {
    final track = await this.track(id);
    if (track == null || !soundCloudPlaysInFull(track)) return null;
    final authorization = track['track_authorization']?.toString();
    final streams = soundCloudStreams(track);
    // Kept only once another kind works: a lost connection says nothing.
    final failed = <String>{};
    bool refused(Uri uri) => _notGiven.contains(uri.pathSegments.last);
    for (final stream in [
      ...streams.where((uri) => !refused(uri)),
      ...streams.where(refused),
    ]) {
      final answer = await _api(
        (key) => stream.replace(
          queryParameters: {
            'client_id': key,
            if (authorization != null && authorization.isNotEmpty)
              'track_authorization': authorization,
          },
        ),
      );
      final url = answer is Map ? answer['url']?.toString() : null;
      final uri = url == null ? null : Uri.tryParse(url);
      if (uri != null && uri.isScheme('https') && uri.host.isNotEmpty) {
        _notGiven
          ..addAll(failed)
          ..remove(stream.pathSegments.last);
        return url;
      }
      failed.add(stream.pathSegments.last);
    }
    return null;
  }
}

/// SoundCloud songs. A stream's address expires (after about two hours):
/// it is kept [addressLife], enough for the next songs of the queue to be
/// looked up ahead, then asked again. The player asks for a new one itself
/// when it cannot read the one it has (after a long pause), see [forget].
class SoundCloudSource extends OndeaSource {
  SoundCloudSource({
    SoundCloudClient? client,
    bool Function()? offline,
    DateTime Function()? clock,
    this.addressLife = const Duration(minutes: 20),
  }) : _given = client,
       _offline = offline ?? (() => offlineMode.value),
       _clock = clock ?? DateTime.now;

  final SoundCloudClient? _given;
  final bool Function() _offline;
  final DateTime Function() _clock;
  final Duration addressLife;

  final _addresses = <String, ({String url, DateTime at})>{};

  SoundCloudClient get client => _given ?? SoundCloudClient.shared;

  @override
  String get id => soundCloudSourceId;

  @override
  Future<String?> streamUrl(String itemId) async {
    if (_offline()) return null;
    final now = _clock();
    _addresses.removeWhere((_, a) => now.difference(a.at) >= addressLife);
    final kept = _addresses[itemId];
    if (kept != null) return kept.url;
    final url = await client.streamUrl(itemId);
    if (url != null) _addresses[itemId] = (url: url, at: now);
    return url;
  }

  @override
  void forget(String itemId) => _addresses.remove(itemId);
}
