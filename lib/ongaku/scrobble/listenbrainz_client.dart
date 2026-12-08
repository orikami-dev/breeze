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

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/scrobble/scrobble_errors.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';

/// ListenBrainz's API (https://listenbrainz.readthedocs.io, checked
/// 2026-12): `https://api.listenbrainz.org/1/...`, the user token in an
/// `Authorization: Token <token>` header.
const listenBrainzHost = 'api.listenbrainz.org';

/// Listens sent in one request (the API takes up to 1,000).
const listenBrainzBatch = 50;

/// What the API's rate limit headers say after a request.
class RateLimit {
  const RateLimit({required this.remaining, required this.resetIn});

  /// Requests left in the current window.
  final int remaining;

  /// Until the window ends.
  final Duration resetIn;

  /// From `X-RateLimit-Remaining` and `X-RateLimit-Reset-In`; null when
  /// they are missing or not numbers.
  static RateLimit? fromHeaders(Map<String, String> headers) {
    final remaining = int.tryParse(headers['x-ratelimit-remaining'] ?? '');
    final resetIn = int.tryParse(headers['x-ratelimit-reset-in'] ?? '');
    if (remaining == null || resetIn == null || resetIn < 0) return null;
    return RateLimit(
      remaining: remaining,
      // Never wait more than an hour on a strange header.
      resetIn: Duration(seconds: resetIn.clamp(0, 3600)),
    );
  }
}

/// A listen as ListenBrainz takes it. `playing_now` listens have no
/// `listened_at`.
Map<String, Object> listenBrainzListen(
  ScrobbleTrack track, {
  bool playingNow = false,
}) {
  final videoId = track.videoId;
  return {
    if (!playingNow) 'listened_at': track.startedAt,
    'track_metadata': {
      'artist_name': track.artist,
      'track_name': track.title,
      if (track.album != null) 'release_name': track.album!,
      'additional_info': {
        'media_player': appName,
        'media_player_version': ongakuVersion,
        'submission_client': appName,
        'submission_client_version': ongakuVersion,
        if (track.duration != null) 'duration_ms': track.duration! * 1000,
        if (videoId != null) ...{
          'music_service': 'youtube.com',
          'origin_url': 'https://www.youtube.com/watch?v=$videoId',
        },
      },
    },
  };
}

/// The body of `POST /1/submit-listens`: `single` for one listen, `import`
/// for several, `playing_now` for the song being played.
Map<String, Object> listenBrainzPayload(
  List<ScrobbleTrack> tracks, {
  bool playingNow = false,
}) {
  if (tracks.isEmpty) throw ArgumentError.value(tracks, 'tracks', 'empty');
  if (playingNow && tracks.length != 1) {
    throw ArgumentError.value(tracks, 'tracks', 'one playing now');
  }
  return {
    'listen_type': playingNow
        ? 'playing_now'
        : tracks.length == 1
        ? 'single'
        : 'import',
    'payload': [
      for (final track in tracks)
        listenBrainzListen(track, playingNow: playingNow),
    ],
  };
}

final _userName = RegExp(r'^[^\u0000-\u001F\u007F]{1,64}$');
final _token = RegExp(r'^[A-Za-z0-9-]{8,128}$');

/// The token as typed, or null when it cannot be one.
String? cleanListenBrainzToken(String value) {
  final token = value.trim();
  return _token.hasMatch(token) ? token : null;
}

/// Client of ListenBrainz: token check and listen submission. Timeouts and
/// a size limit on every answer; the token is never logged nor put in an
/// error message.
class ListenBrainzClient {
  ListenBrainzClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.maxResponseBytes = 256 * 1024,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;
  final int maxResponseBytes;

  /// Rate limit seen on the last answer.
  RateLimit? lastRateLimit;

  Map<String, String> _headers(String token) => {
    'Authorization': 'Token $token',
    'User-Agent': '$appName/$ongakuVersion',
    'Accept': 'application/json',
  };

  /// The ListenBrainz user name of [token]. Throws a [ScrobbleException]:
  /// [ScrobbleFailure.auth] when the token is not valid.
  Future<String> validateToken(String token) async {
    final clean = cleanListenBrainzToken(token);
    if (clean == null) throw const ScrobbleException(ScrobbleFailure.auth);
    final response = await _send(
      () => _client.get(
        Uri.https(listenBrainzHost, '/1/validate-token'),
        headers: _headers(clean),
      ),
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      throw const ScrobbleException(ScrobbleFailure.auth);
    }
    _checkStatus(response);
    final json = _json(response);
    if (json['valid'] != true) {
      throw const ScrobbleException(ScrobbleFailure.auth);
    }
    final name = json['user_name'];
    if (name is! String || !_userName.hasMatch(name.trim())) {
      throw const ScrobbleException(ScrobbleFailure.retry, 'bad answer');
    }
    return name.trim();
  }

  /// Sends [tracks] (up to [listenBrainzBatch]) as listens, or one track as
  /// "playing now". Throws a [ScrobbleException] when they were not taken.
  Future<void> submit(
    String token,
    List<ScrobbleTrack> tracks, {
    bool playingNow = false,
  }) async {
    if (tracks.length > listenBrainzBatch) {
      throw ArgumentError.value(tracks.length, 'tracks', 'too many');
    }
    final body = jsonEncode(
      listenBrainzPayload(tracks, playingNow: playingNow),
    );
    final response = await _send(
      () => _client.post(
        Uri.https(listenBrainzHost, '/1/submit-listens'),
        headers: {..._headers(token), 'Content-Type': 'application/json'},
        body: body,
      ),
    );
    _checkStatus(response);
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const ScrobbleException(ScrobbleFailure.retry, 'timeout');
    } catch (e) {
      // Network errors: their text may hold the address, never the token.
      throw ScrobbleException(ScrobbleFailure.retry, '${e.runtimeType}');
    }
    lastRateLimit = RateLimit.fromHeaders(response.headers);
    if (response.bodyBytes.length > maxResponseBytes) {
      throw const ScrobbleException(ScrobbleFailure.retry, 'answer too large');
    }
    return response;
  }

  void _checkStatus(http.Response response) {
    final status = response.statusCode;
    if (status == 200) return;
    if (status == 401 || status == 403) {
      throw const ScrobbleException(ScrobbleFailure.auth);
    }
    if (status == 429) {
      throw ScrobbleException(
        ScrobbleFailure.retry,
        'rate limited',
        lastRateLimit?.resetIn ?? const Duration(seconds: 10),
      );
    }
    if (status >= 400 && status < 500) {
      throw ScrobbleException(ScrobbleFailure.rejected, 'status $status');
    }
    throw ScrobbleException(ScrobbleFailure.retry, 'status $status');
  }

  Map _json(http.Response response) {
    try {
      final json = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (json is Map) return json;
    } on FormatException {
      // Below.
    }
    throw const ScrobbleException(ScrobbleFailure.retry, 'bad answer');
  }
}
