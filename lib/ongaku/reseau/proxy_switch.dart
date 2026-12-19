/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/services/proxy_manager.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// What the stream lookup asks of the proxy manager: a manifest found
/// through it (directly first, then through public proxies). A seam so
/// tests can count the calls.
abstract interface class BreezeProxyManifests {
  Future<StreamManifest?> manifest(String songId);
}

/// The app's [ProxyManager] (Musify's: public proxy lists Breeze does not
/// run).
class BreezeProxyManagerManifests implements BreezeProxyManifests {
  const BreezeProxyManagerManifests();

  @override
  Future<StreamManifest?> manifest(String songId) =>
      ProxyManager().getSongManifest(songId);
}

/// Breeze 3.1: the stream manifest of [songId], with « Utiliser un proxy »
/// as the only judge.
///
/// [proxyOn]: the proxy manager looks it up (Musify's behaviour, unchanged).
/// Off: a direct lookup only. A failure is thrown as it is: Breeze never
/// falls back on public proxies the user did not turn on (Musify did, on
/// any failed lookup).
Future<StreamManifest?> breezeFetchStreamManifest(
  String songId, {
  required bool proxyOn,
  required Future<StreamManifest?> Function(String songId) direct,
  BreezeProxyManifests proxies = const BreezeProxyManagerManifests(),
  Duration timeout = const Duration(seconds: 30),
}) {
  if (proxyOn) return proxies.manifest(songId).timeout(timeout);
  return direct(songId);
}
