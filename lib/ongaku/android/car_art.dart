/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:musify/main.dart' show isFdroidBuild;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/storage/artwork/artwork_urls.dart';

/// Installed package name, read from Android by the bridge: debug and
/// F-Droid builds add their own suffix to [androidApplicationId].
String? androidPackageName;

/// Package for resources and the artwork provider: the installed one, or the
/// release id until Android answered.
String androidPackageOr({bool fdroid = false}) =>
    androidPackageName ??
    (fdroid ? '$androidApplicationId.fdroid' : androidApplicationId);

String _encode(String value) =>
    base64Url.encode(utf8.encode(value)).replaceAll('=', '');

/// Breeze 3.1: pixels of a cover in a list of the car (rows of the lists,
/// search results, the queue). Only the song playing gets its cover at full
/// resolution ([breezeNowPlayingCarArt]).
const breezeCarRowArtPixels = 300;

/// Artwork the car can load. Android Auto only reads `content://` and
/// `android.resource://` URIs: online covers and the app's files go through
/// the `ongaku_android` artwork provider.
///
/// Breeze 3.1: with [thumb] (a row of a list), a small picture of about
/// [thumb] pixels: YouTube's 320 px frame, album art resized by its server,
/// else the provider's own small copy (`?s=`), made once on the phone.
Uri? carArtUri(Uri? art, {bool fdroid = false, int? thumb}) {
  if (art == null) return null;
  final authority = '${androidPackageOr(fdroid: fdroid)}.ongaku.art';
  final size = thumb == null ? '' : '?s=$thumb';
  Uri web(Uri address) {
    if (thumb != null) {
      final smaller = smallerArtAddress(address, thumb);
      if (smaller != null) {
        return Uri.parse('content://$authority/w/${_encode('$smaller')}');
      }
    }
    return Uri.parse('content://$authority/w/${_encode('$address')}$size');
  }

  switch (art.scheme) {
    case 'https':
      if (art.host.isEmpty) return null;
      return web(art);
    case 'http':
      if (art.host.isEmpty) return null;
      // Breeze 3.0.1: covers of Subsonic servers come from the app's own
      // loopback server (server_art_proxy.dart), which only speaks http;
      // the provider reads those over http, on this phone only.
      if (isLoopbackArt(art)) {
        return Uri.parse('content://$authority/w/${_encode('$art')}$size');
      }
      // The provider only downloads over https; most image hosts serve both.
      return web(art.replace(scheme: 'https'));
    case 'file':
      final path = art.toFilePath();
      return path.isEmpty
          ? null
          : Uri.parse('content://$authority/f/${_encode(path)}$size');
    case '':
      final path = art.toString();
      return path.startsWith('/')
          ? Uri.parse('content://$authority/f/${_encode(path)}$size')
          : null;
    case 'content':
    case 'android.resource':
      return art;
    default:
      // Breeze 3.0.1: anything else ('null' read back from a song without
      // a picture, data:...) shows nothing in the car: no artwork then.
      return null;
  }
}

/// Breeze 3.1: a smaller picture of the same cover that its server makes,
/// for a row of about [pixels]: YouTube's 320 x 180 frame (made for every
/// video, 16:9 like the 1280 px one, no black bands), album art of YouTube
/// Music and Apple resized by their server. Null when the server makes
/// none: the provider then shrinks the picture itself.
Uri? smallerArtAddress(Uri art, int pixels) {
  final url = art.toString();
  final videoId = youtubeVideoIdFromImage(url);
  if (videoId != null) return Uri.parse(YoutubeThumbnail.mq.urlFor(videoId));
  final host = art.host.toLowerCase();
  final resized = host.endsWith('mzstatic.com')
      ? resizeAppleArtwork(url, pixels)
      : resizeGoogleArtwork(url, pixels);
  return resized == url ? null : Uri.tryParse(resized);
}

/// Breeze 3.0.1: an address on this phone (the server covers' proxy).
bool isLoopbackArt(Uri art) =>
    art.scheme == 'http' &&
    (art.host == '127.0.0.1' || art.host == 'localhost') &&
    art.path.startsWith('/art/');

/// Breeze 3.0.1: the extra that gives the media session (car, lock screen,
/// watch) a `content://` cover besides the downloaded bitmap: the queue in
/// the car showed no covers at all, its rows only read a URI. Read by
/// audio_service's `BreezeCarArt` (Java).
const breezeCarArtKey = 'breezeCarArt';

///
/// Breeze 3.1: the small picture of a row ([breezeCarRowArtPixels]): this
/// extra is what the car's lists and queue show. The song playing gets its
/// own, full size, from [breezeNowPlayingCarArt], which replaces this one.
Map<String, String> breezeCarArtExtra(Uri? art, {bool? fdroid}) {
  if (art == null || art.scheme == 'content') return const {};
  final uri = carArtUri(
    art,
    fdroid: fdroid ?? isFdroidBuild,
    thumb: breezeCarRowArtPixels,
  );
  return uri == null ? const {} : {breezeCarArtKey: uri.toString()};
}

/// An icon of the app's drawables for the car (tabs, folders, actions).
Uri androidDrawableUri(String name, {bool fdroid = false}) => Uri.parse(
  'android.resource://${androidPackageOr(fdroid: fdroid)}/drawable/$name',
);

// ---------------------------------------------------------------------------
// Breeze 3.0.2: the cover of the song playing (car, lock screen, watch).

/// The app's picture shown while the cover of the song is downloading.
const breezeWaitingCoverDrawable = 'breeze_auto_cover_song';

/// The car cover of the song playing: [artFile] is its downloaded picture,
/// null while it is not there yet (see audio_service's
/// `breeze_now_playing_art.dart`).
///
/// - Downloaded: the provider's address of that file, with the file's date
///   and size in it (`?v=`): another picture, even at the same place (a
///   download done again, a cover changed), is another address, so the
///   car never keeps the picture it drew for an address before.
/// - Not yet, or the file is gone: the app's waiting picture. Never an
///   address the car would have to download itself (3.0.1): when that
///   download was slow or failed, the car kept the previous song's cover.
Future<Map<String, dynamic>> breezeNowPlayingCarArt(
  MediaItem item,
  String? artFile, {
  bool? fdroid,
}) async {
  final isFdroid = fdroid ?? isFdroidBuild;
  final art = item.artUri;
  if (art != null && art.scheme == 'android.resource') {
    return {breezeCarArtKey: art.toString()};
  }
  if (artFile != null && artFile.startsWith('/')) {
    try {
      final stat = await File(artFile).stat();
      if (stat.type == FileSystemEntityType.file && stat.size > 0) {
        return {
          breezeCarArtKey: carFileArtUri(
            artFile,
            version: '${stat.modified.millisecondsSinceEpoch}-${stat.size}',
            fdroid: isFdroid,
          ).toString(),
        };
      }
    } catch (_) {
      // Unreadable: the waiting picture.
    }
  }
  return {
    breezeCarArtKey: androidDrawableUri(
      breezeWaitingCoverDrawable,
      fdroid: isFdroid,
    ).toString(),
  };
}

/// The provider's address of the picture file [path]; [version] tells
/// two pictures at the same place apart (the provider does not read it).
Uri carFileArtUri(String path, {String? version, bool fdroid = false}) {
  final authority = '${androidPackageOr(fdroid: fdroid)}.ongaku.art';
  final query = version == null || version.isEmpty ? '' : '?v=$version';
  return Uri.parse('content://$authority/f/${_encode(path)}$query');
}

/// Other pictures for [art] when it cannot be had: YouTube makes its
/// 1280 px frame (`maxresdefault`) for recent videos only, so a song's
/// cover may not exist; the 640 then the 480 px frames always come.
List<Uri> breezeArtFallbacks(Uri art) {
  final videoId = youtubeVideoIdFromImage(art.toString());
  if (videoId == null || art.pathSegments.isEmpty) return const [];
  final name = art.pathSegments.last.split('.').first;
  return switch (name) {
    'maxresdefault' => [
      Uri.parse(YoutubeThumbnail.sd.urlFor(videoId)),
      Uri.parse(YoutubeThumbnail.hq.urlFor(videoId)),
    ],
    'sddefault' => [Uri.parse(YoutubeThumbnail.hq.urlFor(videoId))],
    _ => const [],
  };
}

/// Hands both to audio_service, before it starts.
void breezeCarArtInit() {
  AudioService.breezeArtExtras = breezeNowPlayingCarArt;
  AudioService.breezeArtFallbacks = breezeArtFallbacks;
}
