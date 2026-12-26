import '../videos/video_id.dart';
import 'exceptions.dart';

/// Thrown when a video is not available and cannot be processed.
/// This can happen because the video does not exist, is deleted,
/// is private, or due to other reasons.
class VideoUnavailableException extends VideoUnplayableException {
  /// Initializes an instance of [VideoUnavailableException]
  VideoUnavailableException(super.message);

  /// Initializes an instance of [VideoUnplayableException] with a [VideoId]
  VideoUnavailableException.unavailable(VideoId videoId)
      : super("Video '$videoId' is unavailable\n"
            "In most cases, this error indicates that the video doesn't exist, " // ignore: lines_longer_than_80_chars
            'is private, or has been taken down.\n'
            'If you can however open this video in your browser in incognito mode, ' // ignore: lines_longer_than_80_chars
            'it most likely means that YouTube changed something, which broke this library.\n' // ignore: lines_longer_than_80_chars
            'Please report this issue on GitHub in that case.');
}

/// Breeze 3.1.1: the watch page came back without the video (no `og:url`),
/// which YouTube also does for pages that are not the video's (a consent
/// or "confirm you're not a bot" page). The player API may still serve the
/// streams, so callers can try again without the watch page. [hint] tells
/// which page it looked like, for logs (no id, no URL): `consent`,
/// `bot-check`, `status=<playability status>` or `no-og-url`.
class WatchPageUnavailableException extends VideoUnavailableException {
  /// Initializes an instance of [WatchPageUnavailableException].
  WatchPageUnavailableException(VideoId videoId, {required this.hint})
      : super.unavailable(videoId);

  /// What the page looked like (see the class comment).
  final String hint;

  // Breeze 3.3: YouTube writes it with a typographic apostrophe too.
  static final _notABot =
      RegExp(r"confirm you(?:'|\u2019|\\u0027|\\u2019|&#39;)re not a bot");

  /// The [hint] of a watch page [body] that has no `og:url`.
  static String hintOf(String body) {
    if (body.contains('consent.youtube.com') ||
        body.contains('action="https://consent.')) {
      return 'consent';
    }
    if (body.contains('g-recaptcha') ||
        body.contains('unusual traffic') ||
        _notABot.hasMatch(body)) {
      return 'bot-check';
    }
    final status =
        RegExp(r'"playabilityStatus":\{"status":"([A-Z_]{2,32})"')
            .firstMatch(body)
            ?.group(1);
    if (status != null) return 'status=$status';
    return 'no-og-url';
  }
}
