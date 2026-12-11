/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Mode soirée »: the small web server on the host's phone.
///
/// Plain HTTP, on the local network only, for as long as the session runs.
/// What it does to stay harmless:
/// - every address starts with `/s/<token>/`, a random 128-bit token only
///   the QR code carries; anything else is « not found », and an address
///   that keeps guessing is shut out;
/// - only phones of the local network (private IPv4) are answered, and the
///   `Host` header must be this phone's address (no DNS rebinding);
/// - three things only: the page, what plays and comes next (titles,
///   artists, covers), a song search, and adding a song. No file, no
///   library, no account, nothing of the phone;
/// - small bodies (1 KB), short reads, a rate limit per address, two
///   searches at a time;
/// - adding takes a song id from this server's own search results, so a
///   name or cover cannot be made up by the page;
/// - when the session ends, the server stops.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/party_page.dart';
import 'package:musify/ongaku/ensemble/party_queue.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';

/// What the page shows of the host's player.
typedef PartyNowPlaying = ({EnsembleSong? song, List<EnsembleSong> next});

class PartyServer {
  PartyServer({
    required this.queue,
    required this.search,
    required this.nowPlaying,
    required this.hostName,
    this.appLink,
    bool Function()? partyOpen,
    this.allowLoopback = false,
    this.requestsPerMinute = 90,
    this.searchesPerMinute = 15,
  }) : partyOpen = partyOpen ?? (() => true);

  /// Party Mode is on: friends may search and add. Off, the page only
  /// shows what plays (and « Ouvrir dans Breeze »).
  final bool Function() partyOpen;

  final PartyQueue queue;

  /// The host's song search (YouTube); songs that cannot be added are
  /// dropped here.
  final Future<List<EnsembleSong>> Function(String query) search;
  final PartyNowPlaying Function() nowPlaying;
  String Function() hostName;

  /// « Ouvrir dans Breeze » for friends who have the app.
  String? Function()? appLink;
  final bool allowLoopback;
  final int requestsPerMinute;
  final int searchesPerMinute;

  static const int maxBodyBytes = 1024;
  static const int maxQueryRunes = 100;
  static const int maxResults = 8;
  static const int _maxWrongTokens = 20;
  static const int _maxOffered = 400;

  HttpServer? _server;
  String _token = ensembleRandomToken();
  final Map<String, _Bucket> _requests = {};
  final Map<String, _Bucket> _searches = {};
  final Map<String, int> _wrongTokens = {};
  final Map<String, EnsembleSong> _offered = {};
  int _searching = 0;

  String get token => _token;
  int? get port => _server?.port;
  bool get running => _server != null;

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    server
      ..idleTimeout = const Duration(seconds: 10)
      ..autoCompress = false
      ..serverHeader = null;
    _server = server;
    server.listen((request) => unawaited(_handle(request)), onError: (_) {});
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
    _requests.clear();
    _searches.clear();
    _wrongTokens.clear();
    _offered.clear();
  }

  /// A new token; the old QR code stops working.
  void renewToken() {
    _token = ensembleRandomToken();
    _wrongTokens.clear();
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      await _route(request);
    } catch (_) {
      try {
        await _send(request, 500, {'error': 'failed'});
      } catch (_) {}
    }
  }

  Future<void> _route(HttpRequest request) async {
    final remote = request.connectionInfo?.remoteAddress;
    if (remote == null ||
        !isEnsemblePeerAddress(remote, loopback: allowLoopback)) {
      return _refuse(request, 403);
    }
    final ip = remote.address;
    if ((_wrongTokens[ip] ?? 0) >= _maxWrongTokens) {
      return _refuse(request, 403);
    }
    if (!_hostHeaderOk(request)) return _refuse(request, 421);
    if (!(_requests[ip] ??= _Bucket(requestsPerMinute)).take()) {
      return _send(request, 429, {'error': 'slow'});
    }

    final segments = request.uri.pathSegments;
    if (segments.length < 2 || segments[0] != 's' || segments[1] != _token) {
      _wrongTokens[ip] = (_wrongTokens[ip] ?? 0) + 1;
      return _refuse(request, 404);
    }
    final rest = segments.sublist(2).where((s) => s.isNotEmpty).join('/');
    switch ((request.method, rest)) {
      case ('GET', ''):
        return _page(request);
      case ('GET', 'api/state'):
        return _send(request, 200, _state(ip));
      case ('GET', 'api/search'):
        return _search(request, ip);
      case ('POST', 'api/add'):
        return _add(request, ip);
      default:
        return _refuse(request, 404);
    }
  }

  /// Only `<this phone's IPv4>:<port>`: a page reached through a made-up
  /// name (DNS rebinding) is refused.
  bool _hostHeaderOk(HttpRequest request) {
    final host = request.headers.value(HttpHeaders.hostHeader);
    if (host == null) return false;
    final colon = host.lastIndexOf(':');
    if (colon < 0) return false;
    final name = host.substring(0, colon);
    final port = int.tryParse(host.substring(colon + 1));
    final address = InternetAddress.tryParse(name);
    return port == _server?.port &&
        address != null &&
        isEnsemblePeerAddress(address, loopback: allowLoopback);
  }

  Future<void> _page(HttpRequest request) async {
    final strings = EnsembleStrings.forLanguage(_language(request));
    final nonce = ensembleRandomToken();
    final html = partyPageHtml(
      lang: strings.language,
      nonce: nonce,
      config: {
        'api': '/s/$_token/api/',
        'host': ensembleText(hostName(), max: 40) ?? 'Breeze',
        'app': appLink?.call(),
        's': strings.web,
      },
    );
    final response = request.response;
    _secure(response, nonce: nonce);
    response
      ..statusCode = 200
      ..headers.contentType = ContentType.html
      ..write(html);
    await response.close();
  }

  String _language(HttpRequest request) {
    final accept = request.headers.value(HttpHeaders.acceptLanguageHeader);
    return accept != null && accept.trimLeft().toLowerCase().startsWith('fr')
        ? 'fr'
        : 'en';
  }

  Map<String, Object?> _state(String ip) {
    final now = nowPlaying();
    Map<String, Object?> song(EnsembleSong s, {String? by}) => {
      'title': s.title,
      'artist': s.artist,
      'image': s.playable
          ? 'https://i.ytimg.com/vi/${s.id}/mqdefault.jpg'
          : null,
      if (by != null && by.isNotEmpty) 'by': by,
    };
    final byId = {
      for (final item in queue.items)
        if (item.state != PartyItemState.played) item.song.id: item.by,
    };
    return {
      'now': now.song == null ? null : song(now.song!, by: byId[now.song!.id]),
      'next': [for (final s in now.next.take(10)) song(s, by: byId[s.id])],
      'party': partyOpen(),
      'paused': queue.addsPaused,
      'left': queue.leftFor(ip),
    };
  }

  Future<void> _search(HttpRequest request, String ip) async {
    if (!partyOpen()) return _send(request, 403, {'error': 'closed'});
    final raw = request.uri.queryParameters['q'] ?? '';
    final query = ensembleText(raw, max: maxQueryRunes);
    if (query == null) return _send(request, 200, {'songs': <Object>[]});
    if (!(_searches[ip] ??= _Bucket(searchesPerMinute)).take() ||
        _searching >= 2) {
      return _send(request, 429, {'error': 'slow'});
    }
    _searching++;
    List<EnsembleSong> found;
    try {
      found = await search(query).timeout(const Duration(seconds: 12));
    } catch (_) {
      found = const [];
    } finally {
      _searching--;
    }
    final songs = found.where((s) => s.playable).take(maxResults).toList();
    for (final s in songs) {
      _offered.remove(s.id);
      _offered[s.id] = s;
    }
    while (_offered.length > _maxOffered) {
      _offered.remove(_offered.keys.first);
    }
    return _send(request, 200, {
      'songs': [
        for (final s in songs)
          {
            'id': s.id,
            'title': s.title,
            'artist': s.artist,
            'image': 'https://i.ytimg.com/vi/${s.id}/mqdefault.jpg',
          },
      ],
    });
  }

  Future<void> _add(HttpRequest request, String ip) async {
    if (!partyOpen()) return _send(request, 403, {'error': 'closed'});
    // A page of another site cannot send JSON here without asking first
    // (a preflight this server never answers).
    if (request.headers.contentType?.mimeType != 'application/json') {
      return _send(request, 415, {'error': 'json'});
    }
    final origin = request.headers.value('origin');
    if (origin != null &&
        origin != 'http://${request.headers.value(HttpHeaders.hostHeader)}') {
      return _refuse(request, 403);
    }
    final Uint8List body;
    try {
      body = await _readBody(request);
    } catch (_) {
      return _send(request, 413, {'error': 'too_large'});
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(body));
    } catch (_) {
      decoded = null;
    }
    if (decoded is! Map) return _send(request, 400, {'error': 'invalid'});
    final id = decoded['id'];
    final song = id is String ? _offered[id] : null;
    if (song == null) {
      return _send(request, 200, {'result': PartyAddResult.invalid.name});
    }
    final result = queue.add(
      song,
      client: ip,
      by: decoded['by'] is String ? decoded['by'] as String : null,
    );
    return _send(request, 200, {
      'result': result.name,
      'left': queue.leftFor(ip),
    });
  }

  Future<Uint8List> _readBody(HttpRequest request) async {
    if (request.contentLength > maxBodyBytes) throw const FormatException();
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request.timeout(const Duration(seconds: 5))) {
      if (bytes.length + chunk.length > maxBodyBytes) {
        throw const FormatException();
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  void _secure(HttpResponse response, {String? nonce}) {
    final script = nonce == null ? "'none'" : "'nonce-$nonce'";
    response.headers
      ..set('Cache-Control', 'no-store')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('X-Frame-Options', 'DENY')
      ..set(
        'Content-Security-Policy',
        "default-src 'none'; script-src $script; style-src $script; "
            "img-src https://i.ytimg.com; connect-src 'self'; "
            "base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
      );
  }

  Future<void> _send(HttpRequest request, int status, Object body) async {
    final response = request.response;
    _secure(response);
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await response.close();
  }

  Future<void> _refuse(HttpRequest request, int status) async {
    final response = request.response;
    _secure(response);
    response
      ..statusCode = status
      ..persistentConnection = false;
    await response.close();
  }
}

/// A rate limit: [perMinute] requests, refilled over the minute.
class _Bucket {
  _Bucket(this.perMinute) : _tokens = perMinute.toDouble();

  final int perMinute;
  double _tokens;
  final Stopwatch _watch = Stopwatch()..start();
  int _last = 0;

  bool take() {
    final now = _watch.elapsedMilliseconds;
    _tokens = (_tokens + (now - _last) / 60000 * perMinute).clamp(
      0,
      perMinute.toDouble(),
    );
    _last = now;
    if (_tokens < 1) return false;
    _tokens -= 1;
    return true;
  }
}
