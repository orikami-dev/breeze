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
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/podcasts/podcast_feed_parser.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/reseau/net_guards.dart' show ondeaSafeCoverUrl;

const podcastUserAgent = '$appName/$ongakuVersion (podcasts)';

enum PodcastError {
  /// No answer (offline, timeout, server down, refused by the platform).
  network,

  /// An answer, but not a podcast feed (or not JSON from the directory).
  notFeed,

  /// The directory asks apps to slow down (about 20 searches a minute).
  busy,
}

class PodcastException implements Exception {
  const PodcastException(this.error, [this.detail = '']);

  final PodcastError error;
  final String detail;

  @override
  String toString() => 'PodcastException(${error.name}) $detail';
}

/// A show as Apple's directory lists it.
class PodcastDirectoryEntry {
  const PodcastDirectoryEntry({
    required this.itunesId,
    required this.title,
    this.author,
    this.artwork,
    this.feedUrl,
    this.genre,
  });

  final int itunesId;
  final String title;
  final String? author;
  final String? artwork;

  /// Missing in the charts: [PodcastDirectory.lookup] finds it.
  final String? feedUrl;
  final String? genre;

  PodcastShow? toShow() {
    final feed = feedUrl;
    if (feed == null) return null;
    return PodcastShow(
      feedUrl: feed,
      title: title,
      author: author,
      artwork: artwork,
      itunesId: itunesId,
    );
  }
}

/// Reads a JSON answer of the iTunes Search API (`/search` or `/lookup`
/// with `media=podcast`). Entries without a valid id, name or feed are left
/// out. Throws [FormatException] when it is not such an answer.
List<PodcastDirectoryEntry> parseItunesSearch(Object? json) {
  if (json is! Map) throw const FormatException('not an object');
  final results = json['results'];
  if (results is! List) throw const FormatException('no results');
  final seen = <int>{};
  final list = <PodcastDirectoryEntry>[];
  for (final item in results.take(200)) {
    if (item is! Map) continue;
    final kind = item['kind'] ?? item['wrapperType'];
    if (kind != null && kind != 'podcast' && kind != 'track') continue;
    final id = item['collectionId'] ?? item['trackId'];
    final title = podcastText(item['collectionName'] ?? item['trackName']);
    final feed = podcastUrl(item['feedUrl']);
    if (id is! int || id <= 0 || title == null || feed == null) continue;
    if (!seen.add(id)) continue;
    list.add(
      PodcastDirectoryEntry(
        itunesId: id,
        title: title,
        author: podcastText(item['artistName']),
        artwork: _artwork(item['artworkUrl600'] ?? item['artworkUrl100']),
        feedUrl: feed.toString(),
        genre: podcastText(item['primaryGenreName'], max: 40),
      ),
    );
  }
  return list;
}

/// Reads Apple's top podcasts chart (`rss.marketingtools.apple.com`), in
/// chart order. It has no feed addresses.
List<PodcastDirectoryEntry> parseTopPodcasts(Object? json) {
  if (json is! Map) throw const FormatException('not an object');
  final feed = json['feed'];
  if (feed is! Map) throw const FormatException('no feed');
  final results = feed['results'];
  if (results is! List) throw const FormatException('no results');
  final seen = <int>{};
  final list = <PodcastDirectoryEntry>[];
  for (final item in results.take(200)) {
    if (item is! Map) continue;
    final id = int.tryParse(item['id']?.toString() ?? '');
    final title = podcastText(item['name']);
    if (id == null || id <= 0 || title == null || !seen.add(id)) continue;
    final genres = item['genres'];
    list.add(
      PodcastDirectoryEntry(
        itunesId: id,
        title: title,
        author: podcastText(item['artistName']),
        artwork: _artwork(item['artworkUrl100']),
        genre: genres is List && genres.isNotEmpty && genres.first is Map
            ? podcastText((genres.first as Map)['name'], max: 40)
            : null,
      ),
    );
  }
  return list;
}

/// Apple's pictures come in any size: 600 px is enough for a page.
String? _artwork(Object? value) {
  final url = ondeaSafeCoverUrl(value is String ? value : null);
  if (url == null) return null;
  return url.replaceFirst(RegExp(r'/\d{2,4}x\d{2,4}(bb|cc)?\.'), '/600x600bb.');
}

final _countryPattern = RegExp(r'^[a-z]{2}$');

/// Apple's podcast directory: search (iTunes Search API, no key), the top
/// chart of a country, and the feed address of a charted show.
///
/// Apple allows about 20 calls a minute: answers are kept in memory
/// (searches 1 hour, the chart 6 hours) and calls past 18 a minute are
/// refused here with [PodcastError.busy]. HTTPS only, a timeout on every
/// call and a size limit on every answer.
class PodcastDirectory {
  PodcastDirectory({
    http.Client? client,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 10),
    this.maxBytes = 2 * 1024 * 1024,
    this.maxCallsPerMinute = 18,
  }) : _client = client ?? http.Client(),
       _clock = clock ?? DateTime.now;

  static PodcastDirectory shared = PodcastDirectory();

  final http.Client _client;
  final DateTime Function() _clock;
  final Duration timeout;
  final int maxBytes;
  final int maxCallsPerMinute;

  final _calls = <DateTime>[];
  final _cache = <String, (DateTime, Object)>{};

  static String country(String? code) {
    final c = code?.trim().toLowerCase();
    return c != null && _countryPattern.hasMatch(c) ? c : 'us';
  }

  /// Shows whose name, author or keywords match [term].
  Future<List<PodcastDirectoryEntry>> search(
    String term, {
    String? countryCode,
    int limit = 30,
  }) async {
    final query = podcastText(term, max: 100);
    if (query == null) return const [];
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': query,
      'media': 'podcast',
      'entity': 'podcast',
      'country': country(countryCode),
      'limit': '${limit.clamp(1, 50)}',
    });
    return _get(uri, parseItunesSearch, const Duration(hours: 1));
  }

  /// The most followed shows of a country, in chart order.
  Future<List<PodcastDirectoryEntry>> top({
    String? countryCode,
    int limit = 25,
  }) {
    final uri = Uri.https(
      'rss.marketingtools.apple.com',
      '/api/v2/${country(countryCode)}/podcasts/top/${limit.clamp(1, 100)}/podcasts.json',
    );
    return _get(uri, parseTopPodcasts, const Duration(hours: 6));
  }

  /// The show of a chart entry, with its feed address, or null.
  Future<PodcastShow?> lookup(int itunesId, {String? countryCode}) async {
    if (itunesId <= 0) return null;
    final uri = Uri.https('itunes.apple.com', '/lookup', {
      'id': '$itunesId',
      'entity': 'podcast',
      'country': country(countryCode),
    });
    final found = await _get(uri, parseItunesSearch, const Duration(days: 1));
    return found.where((e) => e.itunesId == itunesId).firstOrNull?.toShow();
  }

  Future<T> _get<T extends Object>(
    Uri uri,
    T Function(Object? json) parse,
    Duration maxAge,
  ) async {
    final key = uri.toString();
    final now = _clock();
    final cached = _cache[key];
    if (cached != null && now.difference(cached.$1) < maxAge) {
      return cached.$2 as T;
    }
    _calls.removeWhere((t) => now.difference(t) > const Duration(minutes: 1));
    if (_calls.length >= maxCallsPerMinute) {
      throw const PodcastException(PodcastError.busy);
    }
    _calls.add(now);
    http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: const {
              'User-Agent': podcastUserAgent,
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
    } catch (e) {
      throw PodcastException(PodcastError.network, e.runtimeType.toString());
    }
    if (response.statusCode == 403 || response.statusCode == 429) {
      throw const PodcastException(PodcastError.busy);
    }
    if (response.statusCode != 200) {
      throw PodcastException(
        PodcastError.network,
        'status ${response.statusCode}',
      );
    }
    if (response.bodyBytes.length > maxBytes) {
      throw const PodcastException(PodcastError.notFeed, 'too large');
    }
    T result;
    try {
      result = parse(
        jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true)),
      );
    } on FormatException {
      throw const PodcastException(PodcastError.notFeed);
    }
    if (_cache.length > 60) _cache.clear();
    _cache[key] = (now, result);
    return result;
  }
}

/// What a feed request gave.
class PodcastFetch {
  const PodcastFetch({
    required this.url,
    this.feed,
    this.etag,
    this.lastModified,
  });

  /// The address that answered (https when the feed works over https).
  final String url;

  /// Null: unchanged since [etag] / [lastModified] (HTTP 304).
  final PodcastFeed? feed;
  final String? etag;
  final String? lastModified;

  bool get notModified => feed == null;
}

/// Downloads and reads podcast feeds.
///
/// * HTTPS first: an `http://` feed is asked over https, and only when
///   that fails over plain HTTP (Dart's client, not Android's network
///   stack; when the platform refuses it, the feed is reported as out of
///   reach). The audio of episodes may stay plain HTTP: the player reads
///   it through its local proxy.
/// * A timeout to answer and to read, at most [maxBytes] read: a larger
///   feed is cut after its last complete episode.
/// * ETag / Last-Modified: an unchanged feed is not downloaded again.
class PodcastFeedFetcher {
  PodcastFeedFetcher({
    http.Client? client,
    this.answerTimeout = const Duration(seconds: 15),
    this.readTimeout = const Duration(seconds: 40),
    this.maxBytes = 6 * 1024 * 1024,
  }) : _client = client ?? http.Client();

  static PodcastFeedFetcher shared = PodcastFeedFetcher();

  final http.Client _client;
  final Duration answerTimeout;
  final Duration readTimeout;
  final int maxBytes;

  /// The addresses tried for [url], in order.
  static List<Uri> candidates(String url) {
    final uri = podcastUrl(url);
    if (uri == null) return const [];
    if (uri.isScheme('https')) return [uri];
    return [
      uri.replace(scheme: 'https', port: uri.port == 80 ? 443 : null),
      uri,
    ];
  }

  Future<PodcastFetch> fetch(
    String url, {
    String? etag,
    String? lastModified,
  }) async {
    final list = candidates(url);
    if (list.isEmpty) throw const PodcastException(PodcastError.notFeed);
    Object? lastError;
    for (final uri in list) {
      try {
        return await _fetchOne(
          uri,
          etag: uri.toString() == url ? etag : null,
          lastModified: uri.toString() == url ? lastModified : null,
        );
      } on PodcastException catch (e) {
        // Over https the server answered with something else than a
        // feed: plain HTTP would not do better.
        if (e.error == PodcastError.notFeed) rethrow;
        lastError = e;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastError is PodcastException) throw lastError;
    throw PodcastException(
      PodcastError.network,
      lastError.runtimeType.toString(),
    );
  }

  Future<PodcastFetch> _fetchOne(
    Uri uri, {
    String? etag,
    String? lastModified,
  }) async {
    final request = http.Request('GET', uri)
      ..followRedirects = true
      ..maxRedirects = 5
      ..headers.addAll({
        'User-Agent': podcastUserAgent,
        'Accept': 'application/rss+xml, application/xml;q=0.9, text/xml;q=0.9, */*;q=0.5',
        'If-None-Match': ?etag,
        'If-Modified-Since': ?lastModified,
      });
    final response = await _client.send(request).timeout(answerTimeout);
    final headers = response.headers;
    String? header(String name) => podcastText(headers[name]);
    if (response.statusCode == 304) {
      unawaited(response.stream.listen(null).cancel());
      return PodcastFetch(
        url: uri.toString(),
        etag: etag,
        lastModified: lastModified,
      );
    }
    if (response.statusCode != 200) {
      unawaited(response.stream.listen(null).cancel());
      throw PodcastException(
        PodcastError.network,
        'status ${response.statusCode}',
      );
    }
    final (bytes, cut) = await _read(response.stream);
    final text = decodeFeedBytes(bytes);
    PodcastFeed feed;
    try {
      feed = parsePodcastFeed(text, feedUrl: uri.toString(), truncated: cut);
    } on FormatException {
      throw const PodcastException(PodcastError.notFeed);
    }
    return PodcastFetch(
      url: uri.toString(),
      feed: feed,
      etag: header('etag'),
      lastModified: header('last-modified'),
    );
  }

  /// At most [maxBytes]; true when there was more.
  Future<(Uint8List, bool)> _read(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    final done = Completer<bool>();
    late final StreamSubscription<List<int>> subscription;
    subscription = stream.listen(
      (chunk) {
        final room = maxBytes - builder.length;
        if (chunk.length >= room) {
          builder.add(chunk.sublist(0, room));
          unawaited(subscription.cancel());
          if (!done.isCompleted) done.complete(true);
          return;
        }
        builder.add(chunk);
      },
      onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        if (!done.isCompleted) done.complete(false);
      },
      cancelOnError: true,
    );
    try {
      final cut = await done.future.timeout(readTimeout);
      return (builder.takeBytes(), cut);
    } on TimeoutException {
      unawaited(subscription.cancel());
      throw const PodcastException(PodcastError.network, 'read timeout');
    }
  }
}

final _latin1Declaration = RegExp(
  r'''^\s*<\?xml[^>]*encoding\s*=\s*["'](iso-8859-1|latin-?1|windows-1252)["']''',
  caseSensitive: false,
);

/// A feed's bytes as text: UTF-8 (broken sequences replaced), or Latin-1
/// when the feed says so.
String decodeFeedBytes(Uint8List bytes) {
  final head = latin1.decode(
    bytes.length > 200 ? Uint8List.sublistView(bytes, 0, 200) : bytes,
  );
  if (_latin1Declaration.hasMatch(head)) return latin1.decode(bytes);
  return utf8.decode(bytes, allowMalformed: true);
}
