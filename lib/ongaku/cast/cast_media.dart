/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: turns the song the player resolved (a file on the phone or
/// a stream address) into what a receiver can fetch: an address on the
/// phone's relay, with the right type, a cover it can show, and a fresh
/// YouTube address when the old one is about to expire.
library;

import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/cast_proxy.dart';

/// What the cast needs to know of a song (from Musify's song map).
class CastSongInfo {
  const CastSongInfo({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.artUri,
    this.duration,
    this.live = false,
    this.youtube = false,
  });

  /// The song's `ytid` (YouTube id, `local:`, `src:`...).
  final String id;
  final String title;
  final String? artist;
  final String? album;
  final Uri? artUri;
  final Duration? duration;
  final bool live;

  /// A YouTube song: its stream wants the phone's headers and expires.
  final bool youtube;
}

class CastUnsupported implements Exception {
  const CastUnsupported(this.reason);
  final String reason;
  @override
  String toString() => 'Cannot cast: $reason';
}

class CastMediaResolver {
  CastMediaResolver({
    required this.headersFor,
    required this.freshUrl,
    this.mp4UrlFor,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// The request headers of a YouTube stream (the client that made it).
  final Map<String, String> Function(String id) headersFor;

  /// A new stream address for a song (cache dropped first), or null.
  final Future<String?> Function(String id) freshUrl;

  /// An MP4/AAC stream address of a YouTube song, for DLNA TVs that do
  /// not play WebM/Opus; null when there is none.
  final Future<String?> Function(String id)? mp4UrlFor;

  final DateTime Function() _now;

  /// [source] is what the player resolved: a file path when [isFile],
  /// else a stream address.
  Future<CastMedia> resolve({
    required CastSongInfo song,
    required String source,
    required bool isFile,
    required CastDevice device,
    required CastProxy proxy,
  }) async {
    final String url;
    final String type;
    if (isFile) {
      type = castContentTypeForPath(source);
      url = proxy.register(CastFileSource(source, type));
    } else {
      var uri = Uri.tryParse(source);
      if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
        throw const CastUnsupported('address');
      }
      if (song.youtube && song.live) throw const CastUnsupported('live');
      if (uri.path.endsWith('.m3u8')) throw const CastUnsupported('hls');
      if (song.youtube) {
        final expiry = castUrlExpiry(uri);
        if (expiry != null &&
            expiry.isBefore(_now().add(const Duration(minutes: 2)))) {
          final fresh = Uri.tryParse(await freshUrl(song.id) ?? '');
          if (fresh != null && fresh.isScheme('https')) uri = fresh;
        }
        if (device.kind == CastKind.dlna &&
            castContentTypeForUrl(uri) == 'audio/webm' &&
            mp4UrlFor != null) {
          final mp4 = Uri.tryParse(await mp4UrlFor!(song.id) ?? '');
          if (mp4 != null && mp4.isScheme('https')) uri = mp4;
        }
      }
      type = castContentTypeForUrl(uri);
      url = proxy.register(
        CastRemoteSource(
          uri,
          type,
          headers: song.youtube
              ? headersFor(song.id)
              : const {'User-Agent': 'Breeze'},
          refresh: song.youtube
              ? () async => Uri.tryParse(await freshUrl(song.id) ?? '')
              : null,
        ),
      );
    }
    return CastMedia(
      url: url,
      contentType: type,
      title: song.title,
      artist: song.artist,
      album: song.album,
      artUrl: _art(song.artUri, device, proxy),
      duration: song.duration,
      live: song.live,
    );
  }

  /// A cover the receiver can fetch: Google Cast devices get HTTPS covers
  /// directly; files, plain HTTP (the app's covers on 127.0.0.1) and every
  /// cover for DLNA (many TVs have no HTTPS) go through the relay.
  String? _art(Uri? art, CastDevice device, CastProxy proxy) {
    if (art == null) return null;
    try {
      if (art.isScheme('file')) {
        final path = art.toFilePath();
        return proxy.register(
          CastFileSource(path, castContentTypeForPath(path)),
        );
      }
      if (art.isScheme('https') && device.kind == CastKind.chromecast) {
        return art.toString();
      }
      if (art.isScheme('https') ||
          (art.isScheme('http') && art.host == '127.0.0.1')) {
        final type = castContentTypeForPath(art.path);
        return proxy.register(
          CastRemoteSource(
            art,
            type.startsWith('image/') ? type : 'image/jpeg',
          ),
        );
      }
    } catch (_) {}
    return null;
  }
}
