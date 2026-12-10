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
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/scrobble/lastfm_client.dart' show lastFmEndpoint;

/// Breeze 2.3: reads a Last.fm user's public history (top artists, top
/// tracks, loved tracks) with the user's own API key. Read methods only:
/// unsigned GETs over HTTPS, nothing is ever written to Last.fm.
///
/// Last.fm API (https://www.last.fm/api, checked 2026-12):
/// `user.getTopArtists` / `user.getTopTracks` (`user`, `period` =
/// overall | 7day | 1month | 3month | 6month | 12month, `limit`, `page`),
/// `user.getLovedTracks` (`user`, `limit`, `page`). Errors come as
/// `{"error": code, "message": ...}`: 6 invalid parameters (an unknown
/// user), 10 invalid key, 26 suspended key, 29 rate limit, 8 / 11 / 16
/// temporary. Requests are spaced ([LastFmImportClient.gap]) to stay at a
/// few per second.

/// Why an import failed.
enum LastFmImportFailure { user, key, rate, network, cancelled }

class LastFmImportException implements Exception {
  const LastFmImportException(this.failure, [this.reason = '']);

  final LastFmImportFailure failure;

  /// For the journal: never the key nor the user name.
  final String reason;

  @override
  String toString() => 'LastFmImportException(${failure.name} $reason)';
}

/// The periods Last.fm knows.
enum LastFmPeriod {
  overall('overall'),
  year('12month');

  const LastFmPeriod(this.value);
  final String value;
}

/// An artist of the user's top list.
class LastFmArtist {
  const LastFmArtist(this.name, this.plays);

  final String name;
  final int plays;
}

/// A track of the user's top list or loved tracks.
class LastFmTrack {
  const LastFmTrack(this.title, this.artist, {this.plays = 0, this.lovedAt});

  final String title;
  final String artist;
  final int plays;

  /// When it was loved (loved tracks).
  final DateTime? lovedAt;
}

/// Last.fm user names: a letter, then letters, digits, `_` or `-` (2 to
/// 15 on the site; a little more accepted).
final _userName = RegExp(r'^[A-Za-z][A-Za-z0-9_\-]{1,31}$');

/// The user name trimmed, or null when it cannot be a Last.fm one.
String? cleanLastFmUser(String raw) {
  final name = raw.trim();
  return _userName.hasMatch(name) ? name : null;
}

final _apiKey = RegExp(r'^[A-Za-z0-9]{32}$');
final _control = RegExp(r'[\u0000-\u001F\u007F]');

const _maxName = 300;

/// [value] as a clean name, or null.
String? _name(Object? value) {
  if (value is! String) return null;
  final name = value.replaceAll(_control, ' ').trim();
  if (name.isEmpty || name.length > _maxName) return null;
  return name;
}

int _count(Object? value) {
  final n = value is int ? value : int.tryParse('$value');
  return n == null || n < 0 ? 0 : n;
}

/// One item or a list of them (Last.fm's JSON gives a single item as an
/// object).
List<Map> _items(Object? raw) => [
  if (raw is Map) raw,
  if (raw is List)
    for (final item in raw)
      if (item is Map) item,
];

/// Parses a `topartists` answer.
List<LastFmArtist> parseLastFmTopArtists(Map json) {
  final root = json['topartists'];
  if (root is! Map) return const [];
  return [
    for (final item in _items(root['artist']))
      if (_name(item['name']) case final name?)
        LastFmArtist(name, _count(item['playcount'])),
  ];
}

String? _artistOf(Map item) {
  final artist = item['artist'];
  if (artist is Map) return _name(artist['name'] ?? artist['#text']);
  return _name(artist);
}

/// Parses a `toptracks` answer.
List<LastFmTrack> parseLastFmTopTracks(Map json) {
  final root = json['toptracks'];
  if (root is! Map) return const [];
  return [
    for (final item in _items(root['track']))
      if ((_name(item['name']), _artistOf(item)) case (
        final title?,
        final artist?,
      ))
        LastFmTrack(title, artist, plays: _count(item['playcount'])),
  ];
}

/// Parses a `lovedtracks` answer.
List<LastFmTrack> parseLastFmLovedTracks(Map json) {
  final root = json['lovedtracks'];
  if (root is! Map) return const [];
  return [
    for (final item in _items(root['track']))
      if ((_name(item['name']), _artistOf(item)) case (
        final title?,
        final artist?,
      ))
        LastFmTrack(title, artist, lovedAt: _date(item['date'])),
  ];
}

DateTime? _date(Object? raw) {
  if (raw is! Map) return null;
  final uts = int.tryParse('${raw['uts']}');
  // From 2002 (Last.fm's start) to a day ahead.
  if (uts == null || uts < 1009843200 || uts > 4102444800) return null;
  return DateTime.fromMillisecondsSinceEpoch(uts * 1000);
}

/// The number of pages of an answer (`@attr.totalPages`), 1 when unknown.
int _totalPages(Map json, String rootKey) {
  final root = json[rootKey];
  final attr = root is Map ? root['@attr'] : null;
  final pages = attr is Map ? int.tryParse('${attr['totalPages']}') : null;
  return pages == null || pages < 1 ? 1 : pages;
}

/// Last.fm error codes worth a second try: operation failed, service
/// offline, temporary error, rate limit.
const _retryCodes = {8, 11, 16, 29};

class LastFmImportClient {
  LastFmImportClient({
    required this.apiKey,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.maxResponseBytes = 2 * 1024 * 1024,
    this.gap = const Duration(milliseconds: 350),
    this.pageSize = 200,
    Future<void> Function(Duration)? wait,
  }) : _client = client ?? http.Client(),
       _wait = wait ?? Future<void>.delayed;

  final String apiKey;
  final http.Client _client;
  final Duration timeout;
  final int maxResponseBytes;

  /// Least time between two requests.
  final Duration gap;
  final int pageSize;
  final Future<void> Function(Duration) _wait;
  DateTime? _last;

  /// Most of the user's artists.
  Future<List<LastFmArtist>> topArtists(
    String user, {
    LastFmPeriod period = LastFmPeriod.overall,
    int max = 200,
    bool Function()? cancelled,
  }) => _pages(
    'user.gettopartists',
    'topartists',
    user,
    max,
    parseLastFmTopArtists,
    period: period,
    cancelled: cancelled,
  );

  /// Most of the user's tracks.
  Future<List<LastFmTrack>> topTracks(
    String user, {
    LastFmPeriod period = LastFmPeriod.overall,
    int max = 500,
    bool Function()? cancelled,
  }) => _pages(
    'user.gettoptracks',
    'toptracks',
    user,
    max,
    parseLastFmTopTracks,
    period: period,
    cancelled: cancelled,
  );

  /// The user's loved tracks, newest first.
  Future<List<LastFmTrack>> lovedTracks(
    String user, {
    int max = 500,
    bool Function()? cancelled,
  }) => _pages(
    'user.getlovedtracks',
    'lovedtracks',
    user,
    max,
    parseLastFmLovedTracks,
    cancelled: cancelled,
  );

  Future<List<T>> _pages<T>(
    String method,
    String rootKey,
    String user,
    int max,
    List<T> Function(Map json) parse, {
    LastFmPeriod? period,
    bool Function()? cancelled,
  }) async {
    final name = cleanLastFmUser(user);
    if (name == null) {
      throw const LastFmImportException(LastFmImportFailure.user, 'format');
    }
    if (!_apiKey.hasMatch(apiKey)) {
      throw const LastFmImportException(LastFmImportFailure.key, 'format');
    }
    final out = <T>[];
    final limit = max < pageSize ? max : pageSize;
    final lastPage = (max + limit - 1) ~/ limit;
    for (var page = 1; page <= lastPage; page++) {
      if (cancelled?.call() ?? false) {
        throw const LastFmImportException(LastFmImportFailure.cancelled);
      }
      final json = await _get({
        'method': method,
        'user': name,
        'period': ?period?.value,
        'limit': '$limit',
        'page': '$page',
      });
      final items = parse(json);
      out.addAll(items);
      if (items.isEmpty ||
          out.length >= max ||
          page >= _totalPages(json, rootKey)) {
        break;
      }
    }
    return out.length > max ? out.sublist(0, max) : out;
  }

  Future<Map> _get(Map<String, String> params) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _once(params);
      } on _Retry catch (retry) {
        if (attempt >= 2) {
          throw LastFmImportException(
            retry.code == 29
                ? LastFmImportFailure.rate
                : LastFmImportFailure.network,
            'error ${retry.code}',
          );
        }
        await _wait(Duration(seconds: 2 << attempt));
      }
    }
  }

  Future<Map> _once(Map<String, String> params) async {
    final last = _last;
    if (last != null) {
      final since = DateTime.now().difference(last);
      if (since < gap) await _wait(gap - since);
    }
    _last = DateTime.now();
    final uri = lastFmEndpoint.replace(
      queryParameters: {...params, 'api_key': apiKey, 'format': 'json'},
    );
    if (uri.scheme != 'https') {
      throw const LastFmImportException(LastFmImportFailure.network, 'http');
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: {
              'User-Agent': '$appName/$ongakuVersion',
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const _Retry(-1);
    } catch (e) {
      // Not the URI: it holds the key and the user name.
      logger.log('Last.fm import: request failed (${e.runtimeType})');
      throw const _Retry(-2);
    }
    if (response.bodyBytes.length > maxResponseBytes) {
      throw const LastFmImportException(
        LastFmImportFailure.network,
        'answer too large',
      );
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
      logger.log('Last.fm import: ${params['method']} error $code');
      if (_retryCodes.contains(code)) throw _Retry(code);
      if (code == 10 || code == 26) {
        throw LastFmImportException(LastFmImportFailure.key, 'error $code');
      }
      if (code == 6 || code == 7) {
        throw LastFmImportException(LastFmImportFailure.user, 'error $code');
      }
      throw LastFmImportException(LastFmImportFailure.network, 'error $code');
    }
    if (response.statusCode == 429) throw const _Retry(29);
    if (response.statusCode >= 500) throw _Retry(response.statusCode);
    if (response.statusCode == 404) {
      throw const LastFmImportException(LastFmImportFailure.user, '404');
    }
    if (response.statusCode == 403) {
      throw const LastFmImportException(LastFmImportFailure.key, '403');
    }
    if (response.statusCode != 200 || json is! Map) {
      throw LastFmImportException(
        LastFmImportFailure.network,
        'status ${response.statusCode}',
      );
    }
    return json;
  }

  void close() => _client.close();
}

class _Retry implements Exception {
  const _Retry(this.code);
  final int code;
}
