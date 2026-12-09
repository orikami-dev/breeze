/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Network rules of the music servers.
///
/// Plain HTTP: most home servers answer on `http://192.168.x.x:8096`.
/// Android's network security config stays HTTPS only (it only governs
/// Android's own stack: ExoPlayer, WebViews...). The server calls go
/// through Dart's HTTP client and the songs through just_audio's proxy on
/// 127.0.0.1 (`ondeaSourceStreamHeaders`), so Android never sees the plain
/// HTTP connection. The app itself then allows it only towards the home
/// network: private, link-local and CGNAT (Tailscale) addresses, `.local`
/// / `.lan` / `.home.arpa` names, one-word names, and names whose every
/// address is one of those. A server on the public internet must use HTTPS.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Why a server call failed, as the listener is told.
enum ServerFailure {
  /// Wrong user name or password (or the access was taken back).
  wrongPassword,

  /// No answer: wrong address, server off, other network, timeout.
  unreachable,

  /// Something answered, but not a Jellyfin or Subsonic server.
  notServer,

  /// The HTTPS certificate is not valid for this address.
  certificate,

  /// Plain HTTP to an address outside the home network.
  insecure,

  /// The address cannot be read.
  badAddress,

  /// The server refuses the token login (some LDAP set-ups).
  tokenRefused,

  /// Offline mode is on.
  offline,
}

class ServerException implements Exception {
  const ServerException(this.failure);

  final ServerFailure failure;

  // Never the address nor the request: they may hold a token.
  @override
  String toString() => 'ServerException(${failure.name})';
}

/// The base address of a server typed by the listener, or null.
///
/// Accepts `192.168.1.20:8096`, `music.example.org`, a pasted address of
/// the web app (`.../web/index.html`, `.../app/#/album/...`). Without a
/// scheme, a home network address gets `http://` (what Jellyfin and
/// Navidrome serve by default), anything else `https://`.
Uri? normalizeServerAddress(String input) {
  var text = input.trim();
  if (text.isEmpty || text.length > 512 || text.contains(RegExp('\\s'))) {
    return null;
  }
  final hasScheme = RegExp('^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(text);
  if (!hasScheme) text = 'placeholder://$text';
  var uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
  final host = uri.host.toLowerCase();
  if (!hasScheme) {
    uri = uri.replace(scheme: isHomeNetworkName(host) ? 'http' : 'https');
  }
  if (!(uri.isScheme('http') || uri.isScheme('https'))) return null;
  if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) return null;

  var segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  // Pasted addresses of the web apps or of the API.
  const webTails = {'web', 'app', 'rest', 'index.html'};
  while (segments.isNotEmpty && webTails.contains(segments.last)) {
    segments = segments.sublist(0, segments.length - 1);
  }
  final webAt = segments.indexOf('web');
  if (webAt >= 0) segments = segments.sublist(0, webAt);
  return Uri(
    scheme: uri.scheme,
    host: host,
    port: uri.hasPort ? uri.port : null,
    pathSegments: segments.isEmpty ? null : segments,
  );
}

/// The address as stored: no trailing slash.
String serverAddressText(Uri uri) {
  final text = uri.toString();
  return text.endsWith('/') ? text.substring(0, text.length - 1) : text;
}

/// A name or address that can only be on the home network.
bool isHomeNetworkName(String host) {
  final h = host.toLowerCase();
  if (h.isEmpty) return false;
  final address = InternetAddress.tryParse(
    h.replaceAll(RegExp(r'^\[|\]$'), ''),
  );
  if (address != null) return isHomeNetworkAddress(address);
  if (h == 'localhost') return true;
  if (!h.contains('.')) return true; // "nas", "jellyfin"
  return h.endsWith('.local') ||
      h.endsWith('.lan') ||
      h.endsWith('.home') ||
      h.endsWith('.home.arpa') ||
      h.endsWith('.internal') ||
      h.endsWith('.localdomain');
}

/// Private (RFC 1918), loopback, link-local, CGNAT (100.64/10, used by
/// Tailscale) and IPv6 unique-local addresses.
bool isHomeNetworkAddress(InternetAddress address) {
  final b = address.rawAddress;
  if (address.type == InternetAddressType.IPv4 && b.length == 4) {
    return b[0] == 10 ||
        b[0] == 127 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 169 && b[1] == 254) ||
        (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
  }
  if (address.type == InternetAddressType.IPv6 && b.length == 16) {
    if (address.isLoopback || address.isLinkLocal) return true;
    if ((b[0] & 0xFE) == 0xFC) return true; // fc00::/7
    // IPv4-mapped (::ffff:a.b.c.d).
    final mapped =
        b.sublist(0, 10).every((x) => x == 0) && b[10] == 0xFF && b[11] == 0xFF;
    if (mapped) {
      return isHomeNetworkAddress(
        InternetAddress.fromRawAddress(b.sublist(12)),
      );
    }
  }
  return false;
}

typedef HostLookup = Future<List<InternetAddress>> Function(String host);

final Map<String, (bool, DateTime)> _lanNames = {};

/// Whether plain HTTP may be used towards [uri]: HTTPS always, HTTP only
/// on the home network (see the library comment). A name that is not
/// obviously local is looked up: all its addresses must be local.
Future<bool> serverHttpAllowed(Uri uri, {HostLookup? lookup}) async {
  if (uri.isScheme('https')) return true;
  if (!uri.isScheme('http')) return false;
  final host = uri.host.toLowerCase();
  if (isHomeNetworkName(host)) return true;
  final cached = _lanNames[host];
  if (cached != null &&
      DateTime.now().difference(cached.$2) < const Duration(minutes: 10)) {
    return cached.$1;
  }
  bool allowed;
  try {
    final addresses = await (lookup ?? InternetAddress.lookup)(host)
        .timeout(const Duration(seconds: 5));
    allowed = addresses.isNotEmpty && addresses.every(isHomeNetworkAddress);
  } catch (_) {
    allowed = false;
  }
  _lanNames[host] = (allowed, DateTime.now());
  return allowed;
}

/// Whether [uri] may be used with plain HTTP without a lookup (what the
/// stream code can check synchronously).
bool serverHttpAllowedNow(Uri uri) {
  if (uri.isScheme('https')) return true;
  if (!uri.isScheme('http')) return false;
  final host = uri.host.toLowerCase();
  if (isHomeNetworkName(host)) return true;
  final cached = _lanNames[host];
  return cached != null && cached.$1;
}

/// Answers of a server call.
class ServerResponse {
  const ServerResponse(this.statusCode, this.bytes, {this.contentType = ''});

  ServerResponse.text(this.statusCode, String body, {this.contentType = ''})
    : bytes = utf8.encode(body);

  final int statusCode;
  final List<int> bytes;
  final String contentType;

  String get body => utf8.decode(bytes, allowMalformed: true);

  Object? get json {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }
}

/// HTTP for the server clients: a timeout on every call, answers capped,
/// redirects followed only on the same host (an access token must not go
/// elsewhere), plain HTTP only on the home network, and failures turned
/// into a [ServerFailure]. Never logs an address.
class ServerHttp {
  ServerHttp({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
    this.maxBytes = 12 * 1024 * 1024,
    this.lookup,
    this.userAgent = 'Breeze',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;
  final int maxBytes;
  final HostLookup? lookup;
  final String userAgent;

  Future<ServerResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    String accept = 'application/json',
  }) => _send('GET', uri, headers: headers, accept: accept);

  Future<ServerResponse> post(
    Uri uri, {
    Map<String, String>? headers,
    String? body,
  }) => _send('POST', uri, headers: headers, body: body);

  Future<ServerResponse> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    String? body,
    String accept = 'application/json',
  }) async {
    var target = uri;
    var verb = method;
    for (var hop = 0; hop < 4; hop++) {
      if (!await serverHttpAllowed(target, lookup: lookup)) {
        throw const ServerException(ServerFailure.insecure);
      }
      final request = http.Request(verb, target)
        ..followRedirects = false
        ..headers['User-Agent'] = userAgent
        ..headers['Accept'] = accept;
      if (headers != null) request.headers.addAll(headers);
      if (body != null && verb == 'POST') {
        request.headers['Content-Type'] = 'application/json';
        request.body = body;
      }
      final http.StreamedResponse response;
      try {
        response = await _client.send(request).timeout(timeout);
      } on TimeoutException {
        throw const ServerException(ServerFailure.unreachable);
      } on HandshakeException {
        throw const ServerException(ServerFailure.certificate);
      } on TlsException {
        throw const ServerException(ServerFailure.certificate);
      } on SocketException {
        throw const ServerException(ServerFailure.unreachable);
      } on http.ClientException catch (e) {
        final text = e.message.toUpperCase();
        if (text.contains('CERTIFICATE') || text.contains('HANDSHAKE')) {
          throw const ServerException(ServerFailure.certificate);
        }
        throw const ServerException(ServerFailure.unreachable);
      } on ServerException {
        rethrow;
      } catch (_) {
        throw const ServerException(ServerFailure.unreachable);
      }

      if (response.isRedirect ||
          (response.statusCode >= 300 && response.statusCode < 400)) {
        final location = response.headers['location'];
        final next = location == null ? null : target.resolve(location);
        if (next == null ||
            next.host.toLowerCase() != target.host.toLowerCase() ||
            !(next.isScheme('http') || next.isScheme('https'))) {
          throw const ServerException(ServerFailure.notServer);
        }
        // An HTTPS server must not send the token back over HTTP.
        if (target.isScheme('https') && next.isScheme('http')) {
          throw const ServerException(ServerFailure.insecure);
        }
        target = next;
        if (verb == 'POST') verb = 'GET';
        continue;
      }

      final bytes = <int>[];
      try {
        await for (final chunk in response.stream.timeout(timeout)) {
          bytes.addAll(chunk);
          if (bytes.length > maxBytes) {
            throw const ServerException(ServerFailure.notServer);
          }
        }
      } on ServerException {
        rethrow;
      } catch (_) {
        throw const ServerException(ServerFailure.unreachable);
      }
      return ServerResponse(
        response.statusCode,
        bytes,
        contentType: response.headers['content-type'] ?? '',
      );
    }
    throw const ServerException(ServerFailure.notServer);
  }

  void close() => _client.close();
}

/// Reads a field of a decoded JSON object: [T] or null.
T? field<T>(Object? map, String key) {
  if (map is! Map) return null;
  final value = map[key];
  return value is T ? value : null;
}

/// A whole number read from JSON (numbers may arrive as doubles or text).
int? intField(Object? map, String key) {
  if (map is! Map) return null;
  final value = map[key];
  if (value is int) return value;
  if (value is double && value.isFinite) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}
