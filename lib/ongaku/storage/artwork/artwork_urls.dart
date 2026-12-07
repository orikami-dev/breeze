/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Artwork addresses: best YouTube thumbnail, square crop of 16:9 frames,
/// album art resized on the server to the size shown. Pure functions.
library;

import 'dart:math' as math;

/// One of the fixed thumbnails YouTube makes for every video.
enum YoutubeThumbnail {
  /// 1280×720, 16:9, not made for every video.
  maxres('maxresdefault', letterboxed: false),

  /// 640×480: the 16:9 frame with black bands above and below.
  sd('sddefault', letterboxed: true),

  /// 480×360, letterboxed like [sd]. Always there.
  hq('hqdefault', letterboxed: true),

  /// 320×180, 16:9. Always there.
  mq('mqdefault', letterboxed: false);

  const YoutubeThumbnail(this.file, {required this.letterboxed});

  final String file;

  /// 4:3 picture holding a 16:9 frame between black bands.
  final bool letterboxed;

  /// Extra zoom that hides the black bands when the picture is cropped to a
  /// square: the frame is 3/4 of the picture's height.
  double get squareCropScale => letterboxed ? 4 / 3 : 1;

  String urlFor(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/$file.jpg';
}

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _thumbPath = RegExp(r'^/(?:vi|vi_webp)/([A-Za-z0-9_-]{11})/[^/]+$');

/// The video id of a YouTube thumbnail address (i.ytimg.com,
/// img.youtube.com), or null for anything else.
String? youtubeVideoIdFromImage(String? url) {
  if (url == null || url.isEmpty) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasAuthority) return null;
  final host = uri.host.toLowerCase();
  final isYoutube =
      host == 'img.youtube.com' ||
      host == 'i.ytimg.com' ||
      RegExp(r'^i\d\.ytimg\.com$').hasMatch(host);
  if (!isYoutube) return null;
  return _thumbPath.firstMatch(uri.path)?.group(1);
}

/// Whether [url] is a video frame (a clip) rather than album art.
bool isYoutubeVideoThumbnail(String? url) =>
    youtubeVideoIdFromImage(url) != null;

/// Thumbnails to try for [videoId], best first. With [lowData] (data saver
/// on mobile data, small tiles), the light ones only.
List<YoutubeThumbnail> youtubeThumbnailOrder({bool lowData = false}) =>
    lowData
    ? const [YoutubeThumbnail.mq, YoutubeThumbnail.hq]
    : const [YoutubeThumbnail.maxres, YoutubeThumbnail.sd, YoutubeThumbnail.hq];

/// Whether [id] looks like a YouTube video id.
bool isYoutubeVideoId(String? id) => id != null && _videoId.hasMatch(id);

final _googleSize = RegExp(r'=(?:w\d+-h\d+|s\d+)[^/=]*$');

/// Album art from YouTube Music (lh3.googleusercontent.com, yt3.ggpht.com)
/// is resized by the server from a suffix such as `=w60-h60-l90-rj`: ask for
/// [pixels] so a small tile does not download a big picture, nor a big one
/// show a blurry 60 px picture.
String resizeGoogleArtwork(String url, int pixels) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  final host = uri.host.toLowerCase();
  if (!host.endsWith('googleusercontent.com') && !host.endsWith('ggpht.com')) {
    return url;
  }
  final size = pixels.clamp(32, 2048);
  if (_googleSize.hasMatch(url)) {
    return url.replaceFirst(_googleSize, '=w$size-h$size-l90-rj');
  }
  return url;
}

/// Apple artwork (is1-ssl.mzstatic.com/.../100x100bb.jpg) at [pixels].
String resizeAppleArtwork(String url, int pixels) => url.replaceFirst(
  RegExp(r'/\d+x\d+(bb|cc|sr)?\.(jpg|png|webp)$'),
  '/${pixels}x${pixels}bb.jpg',
);

/// Pixels to decode a picture shown at [logicalSize]: the device pixels,
/// rounded up to a step of 64 so tiles of nearly the same size share one
/// decoded image in the cache.
int decodePixels(double logicalSize, double devicePixelRatio) {
  if (!logicalSize.isFinite || logicalSize <= 0) return 256;
  final px = (logicalSize * math.max(1, devicePixelRatio)).ceil();
  final stepped = ((px + 63) ~/ 64) * 64;
  return stepped.clamp(64, 2048);
}

/// The artwork address of a song map, best first: Musify keeps
/// `highResImage`, `image` and `lowResImage`.
String? songArtworkUrl(Map song) {
  for (final key in const ['highResImage', 'image', 'lowResImage']) {
    final value = song[key]?.toString().trim();
    if (value != null && value.isNotEmpty && value != 'null') return value;
  }
  return null;
}

/// The YouTube video id behind a song's artwork when the artwork is a
/// video frame (a clip), else null (album art, local file).
String? songVideoId(Map song) =>
    youtubeVideoIdFromImage(songArtworkUrl(song));
