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
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/scrobble/scrobble_errors.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';

/// A Last.fm API account: its key and shared secret. Breeze 2.1 « Chacun
/// entre ses clés »: each user enters their own (Settings > Sources >
/// Scrobbling). Keys given at build time
/// (`--dart-define=LASTFM_API_KEY=... --dart-define=LASTFM_API_SECRET=...`)
/// are only a default for when the user has none.
class LastFmKeys {
  const LastFmKeys(this.apiKey, this.secret);

  static const fromEnvironment = LastFmKeys(
    String.fromEnvironment('LASTFM_API_KEY'),
    String.fromEnvironment('LASTFM_API_SECRET'),
  );

  /// Both trimmed, when they look like Last.fm's (32 letters or digits
  /// each), else null.
  static LastFmKeys? parse(String apiKey, String secret) {
    final key = apiKey.trim();
    final shared = secret.trim();
    if (!_lastFmKey.hasMatch(key) || !_lastFmKey.hasMatch(shared)) return null;
    return LastFmKeys(key, shared);
  }

  final String apiKey;
  final String secret;

  bool get isSet => apiKey.trim().isNotEmpty && secret.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is LastFmKeys && other.apiKey == apiKey && other.secret == secret;

  @override
  int get hashCode => Object.hash(apiKey, secret);

  /// Never the key nor the secret (this may end up in a log).
  @override
  String toString() => 'LastFmKeys(${isSet ? 'set' : 'empty'})';
}

/// Last.fm's API keys and secrets: 32 hexadecimal characters (letters and
/// digits accepted, in case the format changes).
final _lastFmKey = RegExp(r'^[A-Za-z0-9]{32}$');

/// Where users create their API account (checked 2026-12).
const lastFmApiAccountUrl = 'https://www.last.fm/api/account/create';

/// Last.fm's API root (https://www.last.fm/api, checked 2026-12). Write
/// calls are form POSTs; `auth.getMobileSession` must use HTTPS.
final lastFmEndpoint = Uri.https('ws.audioscrobbler.com', '/2.0/');

/// Scrobbles sent in one `track.scrobble` (Last.fm's maximum).
const lastFmBatch = 50;

/// Last.fm's method signature: every parameter but `format` and `callback`,
/// sorted by name (byte order, so `artist[10]` comes before `artist[1]`),
/// written as name then value, the shared secret after them, MD5 of the
/// UTF-8 bytes in hexadecimal.
String lastFmSignature(Map<String, String> params, String secret) {
  final names =
      params.keys.where((k) => k != 'format' && k != 'callback').toList()
        ..sort();
  final buffer = StringBuffer();
  for (final name in names) {
    buffer
      ..write(name)
      ..write(params[name]);
  }
  buffer.write(secret);
  return md5.convert(utf8.encode(buffer.toString())).toString();
}

/// The `track.scrobble` parameters of [tracks], in array notation.
Map<String, String> lastFmScrobbleParams(List<ScrobbleTrack> tracks) => {
  for (var i = 0; i < tracks.length; i++) ...{
    'artist[$i]': tracks[i].artist,
    'track[$i]': tracks[i].title,
    'timestamp[$i]': '${tracks[i].startedAt}',
    if (tracks[i].album != null) 'album[$i]': tracks[i].album!,
    if (tracks[i].duration != null) 'duration[$i]': '${tracks[i].duration}',
  },
};

/// The `track.updateNowPlaying` parameters of [track].
Map<String, String> lastFmNowPlayingParams(ScrobbleTrack track) => {
  'artist': track.artist,
  'track': track.title,
  if (track.album != null) 'album': track.album!,
  if (track.duration != null) 'duration': '${track.duration}',
};

/// A Last.fm session: the user name and the session key (never the
/// password).
class LastFmSession {
  const LastFmSession({required this.name, required this.key});

  final String name;
  final String key;
}

/// Outcome of one `track.scrobble`.
class LastFmScrobbleResult {
  const LastFmScrobbleResult({required this.accepted, required this.ignored});

  final int accepted;
  final int ignored;
}

final _sessionKey = RegExp(r'^[A-Za-z0-9_-]{8,128}$');
final _userName = RegExp(r'^[^\u0000-\u001F\u007F]{1,64}$');

/// Last.fm error codes worth trying again later: operation failed, service
/// offline, temporary error, rate limit.
const _lastFmRetryCodes = {8, 11, 16, 29};

/// Last.fm error codes about the API account: invalid key (10), invalid
/// signature, so a wrong secret (13), suspended key (26).
const _lastFmKeyCodes = {10, 13, 26};

/// Client of Last.fm: mobile session, now playing, scrobbles. Every call is
/// signed with [keys]; timeouts and a size limit on every answer. The
/// password, the session key and the secret are never logged nor put in an
/// error message.
class LastFmClient {
  LastFmClient({
    required this.keys,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.maxResponseBytes = 512 * 1024,
  }) : _client = client ?? http.Client();

  final LastFmKeys keys;
  final http.Client _client;
  final Duration timeout;
  final int maxResponseBytes;

  /// Signs in with the user's name and password (`auth.getMobileSession`).
  /// Throws a [ScrobbleException]: [ScrobbleFailure.auth] for a wrong name
  /// or password.
  Future<LastFmSession> getMobileSession(
    String username,
    String password,
  ) async {
    final json = await _call({
      'method': 'auth.getMobileSession',
      'username': username.trim(),
      'password': password,
    });
    final session = json['session'];
    if (session is Map) {
      final name = session['name'];
      final key = session['key'];
      if (name is String &&
          _userName.hasMatch(name.trim()) &&
          key is String &&
          _sessionKey.hasMatch(key)) {
        return LastFmSession(name: name.trim(), key: key);
      }
    }
    throw const ScrobbleException(ScrobbleFailure.retry, 'bad answer');
  }

  /// Checks [keys] with one cheap signed call (`auth.getToken`, no user
  /// needed). Throws a [ScrobbleException]: [ScrobbleFailure.keys] when
  /// Last.fm refuses the key or the secret.
  Future<void> checkKeys() async {
    final json = await _call({'method': 'auth.getToken'});
    final token = json['token'];
    if (token is! String || token.isEmpty) {
      throw const ScrobbleException(ScrobbleFailure.retry, 'bad answer');
    }
  }

  /// Says [track] is playing. Not retried when it fails (Last.fm's rule).
  Future<void> updateNowPlaying(String sessionKey, ScrobbleTrack track) =>
      _call({
        'method': 'track.updateNowPlaying',
        'sk': sessionKey,
        ...lastFmNowPlayingParams(track),
      });

  /// Scrobbles up to [lastFmBatch] tracks.
  Future<LastFmScrobbleResult> scrobble(
    String sessionKey,
    List<ScrobbleTrack> tracks,
  ) async {
    if (tracks.isEmpty || tracks.length > lastFmBatch) {
      throw ArgumentError.value(tracks.length, 'tracks');
    }
    final json = await _call({
      'method': 'track.scrobble',
      'sk': sessionKey,
      ...lastFmScrobbleParams(tracks),
    });
    final scrobbles = json['scrobbles'];
    final attr = scrobbles is Map ? scrobbles['@attr'] : null;
    if (attr is! Map) {
      throw const ScrobbleException(ScrobbleFailure.retry, 'bad answer');
    }
    return LastFmScrobbleResult(
      accepted: _int(attr['accepted']),
      ignored: _int(attr['ignored']),
    );
  }

  static int _int(Object? value) =>
      value is int ? value : int.tryParse('$value') ?? 0;

  Future<Map> _call(Map<String, String> params) async {
    if (!keys.isSet) {
      throw const ScrobbleException(ScrobbleFailure.rejected, 'no API key');
    }
    final body = {...params, 'api_key': keys.apiKey};
    body['api_sig'] = lastFmSignature(body, keys.secret);
    body['format'] = 'json';
    final http.Response response;
    try {
      response = await _client
          .post(
            lastFmEndpoint,
            headers: {
              'User-Agent': '$appName/$ongakuVersion',
              'Accept': 'application/json',
            },
            body: body,
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const ScrobbleException(ScrobbleFailure.retry, 'timeout');
    } catch (e) {
      throw ScrobbleException(ScrobbleFailure.retry, '${e.runtimeType}');
    }
    if (response.bodyBytes.length > maxResponseBytes) {
      throw const ScrobbleException(ScrobbleFailure.retry, 'answer too large');
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on FormatException {
      json = null;
    }
    final error = json is Map ? json['error'] : null;
    if (error != null) {
      final code = error is int ? error : int.tryParse('$error') ?? -1;
      throw ScrobbleException(_failureOf(code), 'error $code');
    }
    if (response.statusCode >= 500 || response.statusCode == 429) {
      throw ScrobbleException(
        ScrobbleFailure.retry,
        'status ${response.statusCode}',
      );
    }
    if (response.statusCode != 200 || json is! Map) {
      throw ScrobbleException(
        response.statusCode == 200
            ? ScrobbleFailure.retry
            : ScrobbleFailure.rejected,
        'status ${response.statusCode}',
      );
    }
    return json;
  }

  static ScrobbleFailure _failureOf(int code) {
    // 4: wrong name or password (sign in); 9: session key revoked.
    if (code == 4 || code == 9) return ScrobbleFailure.auth;
    if (_lastFmKeyCodes.contains(code)) return ScrobbleFailure.keys;
    if (_lastFmRetryCodes.contains(code)) return ScrobbleFailure.retry;
    return ScrobbleFailure.rejected;
  }
}
