// Breeze 3.0.2: the cover of the song playing, for the media session (car,
// lock screen, notification, watch). See ONDEA.md.
//
// Until 3.0.1 the session got the song's cover as an address the car had
// to fetch through the app's artwork provider while it drew the player,
// before the picture was downloaded: a slow or missing download (YouTube
// has no 1280 px frame for every video) left the car with no cover, or with
// the previous song's, and the same address sent again once the picture
// was there did not make the car look again.
//
// Now the session only ever names a picture that is already on the phone:
// a waiting picture of the app first when the cover is not downloaded yet,
// then the downloaded file under a new address. The app decides both
// addresses ([BreezeNowPlayingArt.extras]) and the other pictures to try
// when one fails ([BreezeNowPlayingArt.fallbacks]).

import 'dart:async';

import 'audio_service.dart' show MediaItem;

/// What the app adds to a song sent to the session: [artFile] is the
/// downloaded cover, or null while it is not there yet.
typedef BreezeArtExtras = Future<Map<String, dynamic>> Function(
    MediaItem item, String? artFile);

/// Other pictures to try, best first, when [art] cannot be had.
typedef BreezeArtFallbacks = List<Uri> Function(Uri art);

/// Sends the song playing to the session with a cover that is on the phone.
class BreezeNowPlayingArt {
  /// The steps, given by audio_service (and by tests).
  BreezeNowPlayingArt({
    required this.cached,
    required this.download,
    required this.send,
    BreezeArtExtras? extras,
    BreezeArtFallbacks? fallbacks,
  })  : extras = extras ?? _noExtras,
        fallbacks = fallbacks ?? _noFallbacks;

  /// The file of [art] when it is already downloaded, else null.
  final Future<String?> Function(Uri art) cached;

  /// Downloads [art] (a picture of [item]); its file, or null when it
  /// failed.
  final Future<String?> Function(Uri art, MediaItem item) download;

  /// Hands [item] to the media session.
  final Future<void> Function(MediaItem item) send;

  /// The app's extras for a song (its car cover).
  final BreezeArtExtras extras;

  /// The app's other pictures for a cover.
  final BreezeArtFallbacks fallbacks;

  static Future<Map<String, dynamic>> _noExtras(
          MediaItem _, String? __) async =>
      const {};
  static List<Uri> _noFallbacks(Uri _) => const [];

  /// Sends [item] to the session, then again once its cover is downloaded.
  /// [isCurrent] turns false when another song came since: nothing is sent
  /// for this one any more.
  Future<void> run(MediaItem item, bool Function() isCurrent) async {
    final art = item.artUri;
    if (art == null || art.scheme == 'content') {
      await send(item);
      return;
    }
    if (art.scheme == 'android.resource') {
      await _send(item, null, isCurrent);
      return;
    }
    if (art.scheme == 'file') {
      await _send(item, art.toFilePath(), isCurrent);
      return;
    }
    final candidates = <Uri>[art, ..._safeFallbacks(art)];
    for (final candidate in candidates) {
      final file = await _safe(() => cached(candidate));
      if (!isCurrent()) return;
      if (file != null) {
        await _send(item, file, isCurrent);
        return;
      }
    }
    // Not downloaded yet: the title now, with the waiting picture.
    await _send(item, null, isCurrent);
    for (final candidate in candidates) {
      if (!isCurrent()) return;
      final file = await _safe(() => download(candidate, item));
      if (!isCurrent()) return;
      if (file != null) {
        await _send(item, file, isCurrent);
        return;
      }
    }
  }

  List<Uri> _safeFallbacks(Uri art) {
    try {
      return fallbacks(art);
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _safe(Future<String?> Function() read) async {
    try {
      return await read();
    } catch (_) {
      return null;
    }
  }

  Future<void> _send(
    MediaItem item,
    String? file,
    bool Function() isCurrent,
  ) async {
    Map<String, dynamic> more;
    try {
      more = await extras(item, file);
    } catch (_) {
      more = const {};
    }
    if (!isCurrent()) return;
    await send(item.copyWith(extras: <String, dynamic>{
      ...?item.extras,
      if (file != null) 'artCacheFile': file,
      ...more,
    }));
  }
}
