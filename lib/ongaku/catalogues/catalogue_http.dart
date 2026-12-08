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
import 'package:musify/ongaku/catalogues/catalogue_cache.dart';

/// A catalogue could not answer (network, status, bad data).
class CatalogueException implements Exception {
  const CatalogueException(this.message);

  final String message;

  @override
  String toString() => 'CatalogueException: $message';
}

/// The part every catalogue client shares: HTTPS GET of JSON with a
/// timeout and a size cap, and answers cached for a while (stale ones
/// still used when the network fails).
abstract class CatalogueHttp {
  CatalogueHttp({
    http.Client? client,
    CatalogueCache? cache,
    DateTime Function()? clock,
    this.requestTimeout = const Duration(seconds: 10),
    this.maxResponseBytes = 3 * 1024 * 1024,
  }) : client = client ?? http.Client(),
       cache = cache ?? MemoryCatalogueCache(),
       clock = clock ?? DateTime.now;

  final http.Client client;
  final CatalogueCache cache;
  final DateTime Function() clock;
  final Duration requestTimeout;
  final int maxResponseBytes;

  /// Cached answers older than this are dropped, even offline.
  static const maxStale = Duration(days: 14);

  /// Name in the logs ('Audius', 'Jamendo').
  String get logName;

  /// The decoded JSON of [uri] (https only).
  Future<Object?> getJson(Uri uri) async {
    if (!uri.isScheme('https')) {
      throw const CatalogueException('https only');
    }
    final http.Response response;
    try {
      response = await client
          .get(
            uri,
            headers: const {
              'User-Agent': 'Breeze',
              'Accept': 'application/json',
            },
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const CatalogueException('timeout');
    } catch (e) {
      throw CatalogueException('network: ${e.runtimeType}');
    }
    if (response.statusCode != 200) {
      throw CatalogueException('status ${response.statusCode}');
    }
    if (response.bodyBytes.length > maxResponseBytes) {
      throw const CatalogueException('answer too large');
    }
    try {
      return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    } on FormatException {
      throw const CatalogueException('not JSON');
    }
  }

  /// A list kept under [key] for [ttl]: the cached one while fresh, else
  /// [load]; when [load] fails, the cached one up to [maxStale] old.
  Future<List<T>> cachedList<T>(
    String key,
    Duration ttl,
    Future<List<T>> Function() load, {
    required Object? Function(T) toJson,
    required T? Function(Object?) fromJson,
  }) async {
    final now = clock();
    (DateTime, Object?)? saved;
    try {
      saved = await cache.read(key);
    } catch (_) {
      saved = null;
    }
    List<T>? decode() {
      final value = saved?.$2;
      if (value is! List) return null;
      return [for (final item in value) ?fromJson(item)];
    }

    if (saved != null && now.difference(saved.$1) < ttl) {
      final fresh = decode();
      if (fresh != null) return fresh;
    }
    try {
      final items = await load();
      try {
        await cache.write(key, [for (final i in items) toJson(i)], now);
      } catch (_) {}
      return items;
    } catch (e) {
      logger.log('$logName: request failed', error: e);
      if (saved != null && now.difference(saved.$1) < maxStale) {
        final stale = decode();
        if (stale != null) return stale;
      }
      if (e is CatalogueException) rethrow;
      throw CatalogueException('${e.runtimeType}');
    }
  }
}

/// The `data` / `results` list of an answer, or a [CatalogueException].
List<Object?> catalogueList(Object? json, String field) {
  if (json is Map && json[field] is List) return json[field] as List;
  throw const CatalogueException('unexpected answer');
}
