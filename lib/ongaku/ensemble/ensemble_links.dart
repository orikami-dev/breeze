/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: the addresses of a session, as the QR code and links carry
/// them, and the checks of an address that comes back from outside.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:musify/ongaku/ensemble/protocol.dart';

/// A random token for URLs: [bytes] random bytes, base64url, no padding.
String ensembleRandomToken([int bytes = 16]) {
  final random = Random.secure();
  return base64UrlEncode(List<int>.generate(bytes, (_) => random.nextInt(256)))
      .replaceAll('=', '');
}

/// Phones on the local network only: private or link-local IPv4 (the same
/// rule as local sync, `lib/services/local_sync_service.dart`).
bool isEnsemblePeerAddress(InternetAddress address, {bool loopback = false}) {
  if (address.type != InternetAddressType.IPv4) return false;
  if (address.isLoopback) return loopback;
  final b = address.rawAddress;
  return b[0] == 10 ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 169 && b[1] == 254);
}

/// Where a guest joins: the host's address, port, and the QR code's key.
class EnsembleJoinTarget {
  const EnsembleJoinTarget({
    required this.host,
    required this.port,
    this.key,
    this.name,
    this.sessionId,
  });

  final String host;
  final int port;

  /// Present when it came from the QR code: no approval needed. Proved to
  /// the host, never sent (Breeze 3.1).
  final String? key;
  final String? name;
  final String? sessionId;

  /// `musify://ensemble/join?h=…&p=…&k=…&n=…`, opened by Breeze from the
  /// web page's « Ouvrir dans Breeze » button.
  Uri toAppLink() => Uri(
    scheme: 'musify',
    host: 'ensemble',
    path: '/join',
    queryParameters: {'h': host, 'p': '$port', 'k': ?key, 'n': ?name},
  );

  /// The same, as an Android intent link a browser opens in the app.
  String toIntentLink(String package) {
    final app = toAppLink();
    return 'intent://ensemble/join?${app.query}'
        '#Intent;scheme=musify;package=$package;end';
  }

  /// A join link from outside (any app or page can open one); null unless
  /// every part is what Breeze writes.
  static EnsembleJoinTarget? parseAppLink(Uri uri, {bool loopback = false}) {
    if (uri.scheme != 'musify' || uri.host != 'ensemble') return null;
    if (uri.path != '/join') return null;
    final query = uri.queryParameters;
    final host = query['h'];
    final port = int.tryParse(query['p'] ?? '');
    final address = host == null ? null : InternetAddress.tryParse(host);
    if (address == null ||
        !isEnsemblePeerAddress(address, loopback: loopback)) {
      return null;
    }
    if (port == null || port < 1024 || port > 65535) return null;
    final key = query['k'];
    if (key != null && !isEnsembleToken(key)) return null;
    return EnsembleJoinTarget(
      host: address.address,
      port: port,
      key: key,
      name: ensembleText(query['n'], max: 60),
    );
  }
}

/// The page friends open: `http://<ip>:<port>/s/<token>/`, and after `#`
/// (never sent by a browser) the [key] that lets Breeze join without asking.
Uri ensemblePartyUrl(String ip, int port, String token, {String? key}) => Uri(
  scheme: 'http',
  host: ip,
  port: port,
  path: '/s/$token/',
  fragment: key == null ? null : 'k=$key',
);

/// The local network address to show in the QR code: Wi-Fi first (the
/// usual `wlan` names), otherwise any private IPv4 address. Null when the
/// phone is on no local network.
Future<String?> ensembleLocalAddress({
  Future<List<NetworkInterface>> Function()? interfaces,
}) async {
  try {
    final list = await (interfaces ?? _ipv4Interfaces)();
    String? fallback;
    for (final interface in list) {
      for (final address in interface.addresses) {
        if (!isEnsemblePeerAddress(address)) continue;
        final name = interface.name.toLowerCase();
        if (name.startsWith('wlan') ||
            name.startsWith('ap') ||
            name.startsWith('swlan') ||
            name.startsWith('en')) {
          return address.address;
        }
        fallback ??= address.address;
      }
    }
    return fallback;
  } catch (_) {
    return null;
  }
}

Future<List<NetworkInterface>> _ipv4Interfaces() =>
    NetworkInterface.list(type: InternetAddressType.IPv4);
