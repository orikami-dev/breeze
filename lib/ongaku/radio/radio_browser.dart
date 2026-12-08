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
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/radio/radio_cache.dart';
import 'package:musify/ongaku/radio/radio_station.dart';

/// "A speaking http agent string", as the directory asks.
const ondeaRadioUserAgent = 'Breeze/2.0';

/// Resolves to every server of the directory (DNS round robin).
const radioBrowserRoundRobinHost = 'all.api.radio-browser.info';

/// Servers known to exist, tried when the DNS lookup gives nothing.
const radioBrowserFallbackHosts = [
  'de1.api.radio-browser.info',
  'de2.api.radio-browser.info',
  'fi1.api.radio-browser.info',
  'nl1.api.radio-browser.info',
  'at1.api.radio-browser.info',
];

final _hostPattern = RegExp(r'^[a-z0-9-]{1,32}\.api\.radio-browser\.info$');

/// Only the directory's own servers are ever contacted, whatever a DNS
/// answer says.
bool isRadioBrowserHost(String host) => _hostPattern.hasMatch(host);

class RadioBrowserException implements Exception {
  const RadioBrowserException(this.message);

  final String message;

  @override
  String toString() => 'RadioBrowserException: $message';
}

/// The directory's recommended discovery: a DNS lookup of
/// [radioBrowserRoundRobinHost], then a reverse lookup of each address to
/// get the server names (HTTPS needs the name). Empty on any failure.
Future<List<String>> discoverRadioBrowserHosts({
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final addresses = await InternetAddress.lookup(radioBrowserRoundRobinHost)
        .timeout(timeout);
    final seen = <String>{};
    final names = await Future.wait(
      addresses
          .where((a) => seen.add(a.address))
          .map(
            (a) => a
                .reverse()
                .timeout(timeout)
                .then<String?>((r) => r.host.toLowerCase())
                .catchError((Object _) => null),
          ),
    );
    return names.whereType<String>().where(isRadioBrowserHost).toSet().toList();
  } catch (_) {
    return const [];
  }
}

/// Client of the free Radio Browser directory (https://www.radio-browser.info).
///
/// * Servers: discovered by DNS, shuffled, then the known ones, then the
///   round robin name; a failing server is skipped for the next one, the
///   last one that answered is tried first.
/// * Every answer is validated ([WorldStation.fromRadioBrowser]) and cached;
///   when no server answers, the cached answer is used even if old.
/// * HTTPS only, a User-Agent of [ondeaRadioUserAgent], a timeout on every
///   request and a size limit on every answer.
class RadioBrowserClient {
  RadioBrowserClient({
    http.Client? client,
    Future<List<String>> Function()? discoverHosts,
    this.cache,
    Random? random,
    DateTime Function()? clock,
    this.requestTimeout = const Duration(seconds: 8),
    this.maxAttempts = 3,
    this.maxResponseBytes = 4 * 1024 * 1024,
  }) : _client = client ?? http.Client(),
       _discoverHosts = discoverHosts ?? discoverRadioBrowserHosts,
       _random = random ?? Random(),
       _clock = clock ?? DateTime.now;

  /// The app's client, caching in Hive. Replaceable in tests.
  static RadioBrowserClient shared = RadioBrowserClient(
    cache: HiveRadioCache(),
  );

  final http.Client _client;
  final Future<List<String>> Function() _discoverHosts;

  /// Where answers are kept between launches (none: always ask).
  final RadioCache? cache;
  final Random _random;
  final DateTime Function() _clock;
  final Duration requestTimeout;

  /// Servers tried for one request before giving up.
  final int maxAttempts;
  final int maxResponseBytes;

  /// Cached answers older than this are still shown without network.
  static const maxStale = Duration(days: 14);

  Future<List<String>>? _hosts;
  String? _goodHost;

  /// The server that answered last, if any.
  String? get currentHost => _goodHost;

  /// Servers in the order they will be tried.
  Future<List<String>> hosts() => _hosts ??= _buildHosts();

  Future<List<String>> _buildHosts() async {
    final list = <String>[];
    void addShuffled(Iterable<String> hosts) {
      final fresh =
          hosts
              .map((h) => h.toLowerCase())
              .where(isRadioBrowserHost)
              .where((h) => !list.contains(h))
              .toSet()
              .toList()
            ..shuffle(_random);
      list.addAll(fresh);
    }

    List<String> discovered;
    try {
      discovered = await _discoverHosts();
    } catch (_) {
      discovered = const [];
    }
    addShuffled(discovered);
    addShuffled(radioBrowserFallbackHosts);
    if (!list.contains(radioBrowserRoundRobinHost)) {
      list.add(radioBrowserRoundRobinHost);
    }
    return list;
  }

  /// GETs [path] from the first server that gives an answer [parse] accepts
  /// ([parse] throws [FormatException] otherwise).
  Future<T> fetch<T>(
    String path,
    Map<String, String> query,
    T Function(Object? json) parse, {
    int? attempts,
  }) async {
    final hosts = await this.hosts();
    final good = _goodHost;
    final ordered = [if (good != null) good, ...hosts.where((h) => h != good)];
    final budget = attempts ?? maxAttempts;
    Object? lastError;
    for (final host in ordered.take(budget)) {
      final uri = Uri.https(host, path, query.isEmpty ? null : query);
      try {
        final response = await _client
            .get(
              uri,
              headers: const {
                'User-Agent': ondeaRadioUserAgent,
                'Accept': 'application/json',
              },
            )
            .timeout(requestTimeout);
        if (response.statusCode != 200) {
          throw RadioBrowserException('status ${response.statusCode}');
        }
        if (response.bodyBytes.length > maxResponseBytes) {
          throw const RadioBrowserException('answer too large');
        }
        final json = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
        final result = parse(json);
        _goodHost = host;
        return result;
      } catch (e) {
        lastError = e;
        if (_goodHost == host) _goodHost = null;
      }
    }
    // Look the servers up again next time: the network may have changed.
    _hosts = null;
    throw RadioBrowserException(
      'no server answered (${lastError.runtimeType})',
    );
  }

  /// Most played stations of a country (ISO 3166-1 alpha-2).
  Future<List<WorldStation>> byCountry(String countryCode, {int limit = 60}) {
    final code = cleanCountryCode(countryCode);
    if (code == null) return Future.value(const []);
    return _stations('/json/stations/bycountrycodeexact/$code', {
      ..._popular,
      'limit': '${_limit(limit)}',
    });
  }

  /// Most played stations with a genre tag, optionally in one country.
  Future<List<WorldStation>> byTag(
    String tag, {
    int limit = 60,
    String? countryCode,
  }) {
    final cleanTag = cleanRadioText(tag, max: 40)?.toLowerCase();
    if (cleanTag == null) return Future.value(const []);
    final code = countryCode == null ? null : cleanCountryCode(countryCode);
    return _stations('/json/stations/search', {
      'tag': cleanTag,
      'tagExact': 'true',
      if (code != null) 'countrycode': code,
      ..._popular,
      'limit': '${_limit(limit)}',
    });
  }

  /// Most played stations of the whole directory.
  Future<List<WorldStation>> top({int limit = 60}) => _stations(
    '/json/stations/search',
    {..._popular, 'limit': '${_limit(limit)}'},
  );

  /// Stations whose name contains [name].
  Future<List<WorldStation>> search(String name, {int limit = 30}) {
    final query = cleanRadioText(name, max: 100);
    if (query == null) return Future.value(const []);
    return _stations('/json/stations/search', {
      'name': query,
      ..._popular,
      'limit': '${_limit(limit)}',
    }, maxAge: const Duration(hours: 1));
  }

  /// Stations by uuid (favourites saved on another device, for instance).
  Future<List<WorldStation>> byUuids(Iterable<String> uuids) {
    final valid =
        uuids
            .map((u) => u.trim().toLowerCase())
            .where(isRadioBrowserUuid)
            .toSet()
            .take(50)
            .toList()
          ..sort();
    if (valid.isEmpty) return Future.value(const []);
    return _stations('/json/stations/byuuid', {'uuids': valid.join(',')});
  }

  /// Countries that have working stations, by name.
  Future<List<RadioCountry>> countries() async {
    const path = '/json/countries';
    const query = {'hidebroken': 'true'};
    final key = _cacheKey(path, query);
    final cached = await _readCache(key);
    if (cached != null && _age(cached) < const Duration(days: 7)) {
      final countries = _parseCountries(cached.items, fromCache: true);
      if (countries.isNotEmpty) return countries;
    }
    try {
      final countries = await fetch(
        path,
        query,
        (json) => _parseCountries(json, fromCache: false),
      );
      await _writeCache(key, countries.map((c) => c.toJson()).toList());
      return countries;
    } on RadioBrowserException {
      if (cached != null && _age(cached) < maxStale) {
        return _parseCountries(cached.items, fromCache: true);
      }
      rethrow;
    }
  }

  /// Tells the directory a station was played (`/json/url/<uuid>`), as it
  /// asks every app to do: it ranks stations by these clicks. Never throws.
  Future<bool> reportClick(String uuid) async {
    final id = uuid.trim().toLowerCase();
    if (!isRadioBrowserUuid(id)) return false;
    try {
      return await fetch('/json/url/$id', const {}, (json) {
        if (json is! Map) throw const FormatException('not an object');
        return json['ok'] == true || json['ok'] == 'true';
      }, attempts: 2);
    } catch (_) {
      return false;
    }
  }

  static const _popular = {
    'order': 'clickcount',
    'reverse': 'true',
    'hidebroken': 'true',
  };

  static int _limit(int limit) => limit.clamp(1, 200);

  Future<List<WorldStation>> _stations(
    String path,
    Map<String, String> query, {
    Duration maxAge = const Duration(hours: 6),
  }) async {
    final key = _cacheKey(path, query);
    final cached = await _readCache(key);
    if (cached != null && _age(cached) < maxAge) {
      return parseCachedStations(cached.items);
    }
    try {
      final stations = await fetch(path, query, parseStationList);
      await _writeCache(key, stations.map((s) => s.toJson()).toList());
      return stations;
    } on RadioBrowserException {
      if (cached != null && _age(cached) < maxStale) {
        return parseCachedStations(cached.items);
      }
      rethrow;
    }
  }

  Duration _age(RadioCacheEntry entry) => _clock().difference(entry.savedAt);

  Future<RadioCacheEntry?> _readCache(String key) async {
    try {
      return await cache?.read(key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String key, List<Object?> items) async {
    try {
      await cache?.write(key, items, _clock());
    } catch (_) {
      // A full or closed cache only costs a slower next start.
    }
  }

  static String _cacheKey(String path, Map<String, String> query) {
    final keys = query.keys.toList()..sort();
    return '$path?${keys.map((k) => '$k=${query[k]}').join('&')}';
  }

  static List<RadioCountry> _parseCountries(
    Object? json, {
    required bool fromCache,
  }) {
    if (json is! List) throw const FormatException('not a list');
    final byCode = <String, RadioCountry>{};
    for (final item in json) {
      final country = fromCache
          ? RadioCountry.fromJson(item)
          : RadioCountry.fromRadioBrowser(item);
      if (country == null) continue;
      // The directory lists a few codes twice under different names.
      final previous = byCode[country.code];
      if (previous == null || previous.stationCount < country.stationCount) {
        byCode[country.code] = country;
      }
    }
    return byCode.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}

/// Validates a station list answer: must be a JSON array; malformed or
/// broken entries are dropped, duplicates (same name in the same country)
/// keep the most played one, which comes first.
List<WorldStation> parseStationList(Object? json) {
  if (json is! List) throw const FormatException('not a list');
  return _dedupe(json.take(1000).map(WorldStation.fromRadioBrowser));
}

/// Reads stations back from the cache, through the same validation.
List<WorldStation> parseCachedStations(List<Object?> items) =>
    _dedupe(items.map(WorldStation.fromJson));

List<WorldStation> _dedupe(Iterable<WorldStation?> stations) {
  final seen = <String>{};
  final result = <WorldStation>[];
  for (final station in stations) {
    if (station == null) continue;
    final key = '${station.name.toLowerCase()}|${station.countryCode ?? ''}';
    if (!seen.add(key) || !seen.add(station.id)) continue;
    result.add(station);
  }
  return result;
}
