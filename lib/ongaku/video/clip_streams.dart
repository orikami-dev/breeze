/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Which video stream of a clip to show, and when the picture has drifted
/// from the music. Pure functions.
library;

import 'package:audio_service/audio_service.dart';
import 'package:musify/ongaku/storage/artwork/artwork_urls.dart';

/// One video-only stream YouTube offers for a clip.
class ClipStreamOption {
  const ClipStreamOption({
    required this.height,
    required this.codec,
    required this.mp4,
    required this.bitrate,
  });

  final int height;

  /// Such as `avc1.4d401f` or `vp9`.
  final String codec;
  final bool mp4;

  /// Bits per second.
  final int bitrate;

  /// H.264 in MP4: decoded by every phone's hardware.
  bool get compatible => mp4 && codec.toLowerCase().startsWith('avc');
}

/// Tallest picture allowed: 720p on Wi-Fi, 480p on mobile data, 360p with
/// the data saver on mobile data.
int clipMaxHeight({required bool metered, required bool dataSaver}) {
  if (metered && dataSaver) return 360;
  if (metered) return 480;
  return 720;
}

/// Index of the stream to play, or null when there is none: the tallest
/// within [maxHeight], H.264 first; the smallest when all are taller.
int? pickClipStream(List<ClipStreamOption> options, int maxHeight) {
  if (options.isEmpty) return null;
  int better(int a, int b) {
    final x = options[a], y = options[b];
    if (x.compatible != y.compatible) return x.compatible ? a : b;
    if (x.height != y.height) return x.height > y.height ? a : b;
    return x.bitrate <= y.bitrate ? a : b;
  }

  int? best;
  for (var i = 0; i < options.length; i++) {
    if (options[i].height > maxHeight || options[i].height <= 0) continue;
    best = best == null ? i : better(best, i);
  }
  if (best != null) return best;
  // All taller than allowed: the smallest, H.264 first.
  var smallest = 0;
  for (var i = 1; i < options.length; i++) {
    final x = options[i], y = options[smallest];
    if (x.height < y.height ||
        (x.height == y.height && x.compatible && !y.compatible)) {
      smallest = i;
    }
  }
  return smallest;
}

/// The clip behind a player item: a YouTube video that is not a local
/// file nor a live stream, or null.
String? clipVideoIdOf(MediaItem? item) {
  if (item == null) return null;
  final extras = item.extras ?? const {};
  if (extras['isLocal'] == true || extras['isLive'] == true) return null;
  final id = extras['ytid']?.toString();
  return isYoutubeVideoId(id) ? id : null;
}

/// What to do when the picture and the music disagree.
enum ClipSync { none, seek }

/// What [decideClipSync] decides: an action and the picture's speed.
typedef ClipSyncPlan = ({ClipSync action, double rate});

/// How the picture follows the music. A seek makes the video stop and
/// load, which shows as a stutter, so it is kept for a real gap (more
/// than [seekBeyond], not while loading, not more often than every
/// [spacing]); a small gap is caught up by playing the picture a little
/// faster or slower (the plan's rate, at most ±8 %) without a stop.
ClipSyncPlan decideClipSync({
  required Duration audio,
  required Duration video,
  required bool buffering,
  required Duration sinceLastFix,
  double speed = 1,
  Duration tolerance = const Duration(milliseconds: 80),
  Duration seekBeyond = const Duration(milliseconds: 1200),
  Duration spacing = const Duration(seconds: 4),
}) {
  if (buffering) return (action: ClipSync.none, rate: speed);
  final ahead = (audio - video).inMilliseconds; // > 0: the picture is late
  if (ahead.abs() > seekBeyond.inMilliseconds) {
    return (
      action: sinceLastFix < spacing ? ClipSync.none : ClipSync.seek,
      rate: speed,
    );
  }
  if (ahead.abs() <= tolerance.inMilliseconds) {
    return (action: ClipSync.none, rate: speed);
  }
  // Catch up in about two seconds.
  final nudge = (ahead / 2000).clamp(-0.08, 0.08);
  return (action: ClipSync.none, rate: speed * (1 + nudge));
}
