/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: the phone's relay for the TV or speaker.
///
/// A receiver cannot always fetch what the phone plays: YouTube addresses
/// want the phone's own request headers (and may be tied to its address),
/// downloaded songs and phone files are only on the phone, many DLNA TVs
/// do not speak HTTPS and choke on long addresses. So while casting, the
/// phone serves the current song (and its cover) on the home network:
/// `http://<phone>:<port>/<key>/<n>`. The server only runs while casting,
/// listens on the Wi-Fi address only, answers GET and HEAD for the few
/// items registered behind a random 128-bit key that changes with every
/// session, and nothing else (404). Plain HTTP stays on the local network:
/// the songs it relays come from HTTPS or from the phone.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:musify/ongaku/cast/dlna_protocol.dart'
    show dlnaContentFeatures, isLanIPv4;

/// What one registered address serves.
sealed class CastProxySource {
  const CastProxySource(this.contentType);
  final String contentType;
}

class CastFileSource extends CastProxySource {
  const CastFileSource(this.path, super.contentType);
  final String path;
}

class CastRemoteSource extends CastProxySource {
  CastRemoteSource(
    this.uri,
    super.contentType, {
    this.headers = const {},
    this.refresh,
  });

  Uri uri;
  final Map<String, String> headers;

  /// Gives a fresh address when the old one answers 403/410 (a YouTube
  /// address that expired); called once per failure.
  final Future<Uri?> Function()? refresh;
}

/// The address type of a song file, from its extension.
String castContentTypeForPath(String path) {
  final dot = path.lastIndexOf('.');
  final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'mp3' => 'audio/mpeg',
    'm4a' || 'mp4' || 'aac' => 'audio/mp4',
    'flac' => 'audio/flac',
    'ogg' || 'oga' || 'opus' => 'audio/ogg',
    'wav' => 'audio/wav',
    'webm' || 'weba' => 'audio/webm',
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    _ => 'audio/mpeg',
  };
}

/// The type of a stream address: YouTube writes it in `mime=`, other
/// addresses by their extension.
String castContentTypeForUrl(Uri uri) {
  final mime = uri.queryParameters['mime'];
  if (mime != null && RegExp(r'^audio/[a-z0-9.+-]{1,20}$').hasMatch(mime)) {
    return mime;
  }
  return castContentTypeForPath(uri.path);
}

/// When a YouTube address stops working (`expire=` in seconds), or null.
DateTime? castUrlExpiry(Uri uri) {
  final value = int.tryParse(uri.queryParameters['expire'] ?? '');
  if (value == null || value <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(value * 1000, isUtc: true);
}

/// One byte range asked by a receiver, for a file of [length] bytes.
/// Null: no (usable) Range header, serve everything. `(-1, -1)`: the
/// range cannot be satisfied (416).
(int, int)? parseByteRange(String? header, int length) {
  if (header == null) return null;
  final match = RegExp(r'^\s*bytes=(\d*)-(\d*)\s*$').firstMatch(header);
  if (match == null) return null; // several ranges or junk: whole file
  final a = match.group(1)!;
  final b = match.group(2)!;
  if (a.isEmpty && b.isEmpty) return null;
  if (a.length > 15 || b.length > 15) return (-1, -1);
  if (a.isEmpty) {
    final suffix = int.parse(b);
    if (suffix == 0 || length == 0) return (-1, -1);
    final start = max(0, length - suffix);
    return (start, length - 1);
  }
  final start = int.parse(a);
  var end = b.isEmpty ? length - 1 : int.parse(b);
  if (start >= length || (b.isNotEmpty && end < start)) return (-1, -1);
  end = min(end, length - 1);
  return (start, end);
}

/// The phone's address to give a receiver at [deviceHost]: the one on
/// the same /24 network, else the first home-network address.
String? pickLocalAddress(List<String> candidates, String deviceHost) {
  final lan = candidates.where(isLanIPv4).toList();
  if (lan.isEmpty) return null;
  final prefix = deviceHost.substring(0, deviceHost.lastIndexOf('.') + 1);
  return lan.firstWhere((a) => a.startsWith(prefix), orElse: () => lan.first);
}

bool _sameText(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

String _newKey() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class CastProxy {
  CastProxy({HttpClient Function()? client})
    : _newClient = client ?? HttpClient.new;

  final HttpClient Function() _newClient;
  HttpServer? _server;
  String _key = _newKey();
  String? _host;
  int _next = 0;
  final _items = <String, CastProxySource>{};
  int _busy = 0;

  /// Requests served at the same time; a receiver uses one or two.
  static const maxConcurrent = 6;

  /// Addresses kept (the current song, the next, their covers).
  static const maxItems = 8;

  bool get running => _server != null;
  String get key => _key;

  /// Starts on [address] (the phone's Wi-Fi address), with a new key.
  Future<void> start(String address) async {
    if (_server != null && _host == address) return;
    await stop();
    _key = _newKey();
    final server = await HttpServer.bind(address, 0);
    server.idleTimeout = const Duration(seconds: 30);
    _server = server;
    _host = address;
    server.listen(
      (request) => unawaited(_handle(request)),
      onError: (Object _) {},
    );
  }

  /// The address a receiver fetches [source] at.
  String register(CastProxySource source) {
    final server = _server;
    if (server == null) throw StateError('proxy not running');
    final id = '${++_next}';
    _items[id] = source;
    while (_items.length > maxItems) {
      _items.remove(_items.keys.first);
    }
    return 'http://$_host:${server.port}/$_key/$id';
  }

  /// The source behind [path] (`/<key>/<id>`), or null: what a request
  /// may get, checked before anything else is read.
  CastProxySource? lookup(String path) {
    final parts = path.split('/');
    if (parts.length != 3 || parts[0].isNotEmpty) return null;
    if (!_sameText(parts[1], _key)) return null;
    if (!RegExp(r'^\d{1,9}$').hasMatch(parts[2])) return null;
    return _items[parts[2]];
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    _host = null;
    _items.clear();
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    if (_busy >= maxConcurrent) {
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close().catchError((Object _) {});
      return;
    }
    _busy++;
    try {
      final head = request.method == 'HEAD';
      if (request.method != 'GET' && !head) {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final source = lookup(request.uri.path);
      if (source == null) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      response.headers
        ..set(HttpHeaders.contentTypeHeader, source.contentType)
        ..set('transferMode.dlna.org', 'Streaming')
        ..set('contentFeatures.dlna.org', dlnaContentFeatures)
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set(HttpHeaders.cacheControlHeader, 'no-store');
      switch (source) {
        case CastFileSource():
          await _serveFile(request, source, head: head);
        case CastRemoteSource():
          await _serveRemote(request, source, head: head);
      }
    } catch (_) {
      try {
        response.statusCode = HttpStatus.notFound;
      } catch (_) {}
    } finally {
      _busy--;
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveFile(
    HttpRequest request,
    CastFileSource source, {
    required bool head,
  }) async {
    final response = request.response;
    final file = File(source.path);
    if (!await file.exists()) {
      response.statusCode = HttpStatus.notFound;
      return;
    }
    final length = await file.length();
    final range = parseByteRange(
      request.headers.value(HttpHeaders.rangeHeader),
      length,
    );
    if (range != null && range.$1 < 0) {
      response
        ..statusCode = HttpStatus.requestedRangeNotSatisfiable
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length');
      return;
    }
    final start = range?.$1 ?? 0;
    final end = range?.$2 ?? length - 1;
    response
      ..statusCode = range == null ? HttpStatus.ok : HttpStatus.partialContent
      ..contentLength = length == 0 ? 0 : end - start + 1;
    if (range != null) {
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$length',
      );
    }
    if (head || length == 0) return;
    await response.addStream(file.openRead(start, end + 1));
  }

  Future<void> _serveRemote(
    HttpRequest request,
    CastRemoteSource source, {
    required bool head,
  }) async {
    final response = request.response;
    final client = _newClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 15);
    try {
      HttpClientResponse? upstream;
      for (var attempt = 0; attempt < 2; attempt++) {
        final uri = source.uri;
        // What the phone itself plays: HTTPS, or a plain-HTTP radio or
        // home server the app already plays through its own proxy.
        if (!uri.isScheme('https') && !uri.isScheme('http')) break;
        final outgoing = await client
            .openUrl(head ? 'HEAD' : 'GET', uri)
            .timeout(const Duration(seconds: 15));
        outgoing
          ..followRedirects = true
          ..maxRedirects = 5;
        source.headers.forEach(outgoing.headers.set);
        final range = request.headers.value(HttpHeaders.rangeHeader);
        if (range != null && range.length < 64) {
          outgoing.headers.set(HttpHeaders.rangeHeader, range);
        }
        final answer = await outgoing.close().timeout(
          const Duration(seconds: 20),
        );
        final expired =
            answer.statusCode == HttpStatus.forbidden ||
            answer.statusCode == HttpStatus.gone;
        if (expired && attempt == 0 && source.refresh != null) {
          await answer.drain<void>().catchError((Object _) {});
          final fresh = await source.refresh!().timeout(
            const Duration(seconds: 25),
            onTimeout: () => null,
          );
          if (fresh == null) {
            response.statusCode = HttpStatus.badGateway;
            return;
          }
          source.uri = fresh;
          continue;
        }
        upstream = answer;
        break;
      }
      if (upstream == null) {
        response.statusCode = HttpStatus.badGateway;
        return;
      }
      final status = upstream.statusCode;
      if (status != HttpStatus.ok && status != HttpStatus.partialContent) {
        await upstream.drain<void>().catchError((Object _) {});
        response.statusCode = status == HttpStatus.requestedRangeNotSatisfiable
            ? status
            : HttpStatus.badGateway;
        return;
      }
      response.statusCode = status;
      if (upstream.contentLength >= 0) {
        response.contentLength = upstream.contentLength;
      }
      final contentRange = upstream.headers.value(
        HttpHeaders.contentRangeHeader,
      );
      if (contentRange != null && contentRange.length < 100) {
        response.headers.set(HttpHeaders.contentRangeHeader, contentRange);
      }
      if (head) {
        await upstream.drain<void>().catchError((Object _) {});
        return;
      }
      await response.addStream(upstream);
    } finally {
      client.close(force: true);
    }
  }
}
