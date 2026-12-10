/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: decides what the lyrics outside the app show, from the
/// player, the app's place (on screen or not) and the two settings. Pure
/// Dart with a channel behind an interface: tested with fakes
/// (test/breeze_bulle_test.dart).
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/bulle/bulle_channel.dart';
import 'package:musify/ongaku/bulle/lyric_follower.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';

typedef BulleLyricsLoader = Future<TimedLyrics?> Function(MediaItem item);

class BulleController {
  BulleController({
    required this.channel,
    required this.lyricsFor,
    required this.floating,
    required this.lockScreen,
    required this.size,
    required this.labels,
    this.pauseHideDelay = const Duration(seconds: 20),
    DateTime Function()? now,
    BulleTimerFactory? timer,
  }) : _timer = timer ?? Timer.new {
    _follower = LyricFollower(onChange: _apply, now: now, timer: timer);
  }

  final BulleChannel channel;
  final BulleLyricsLoader lyricsFor;
  final ValueListenable<bool> floating;
  final ValueListenable<bool> lockScreen;
  final ValueListenable<String> size;

  /// The bubble's texts (`close`, `open`) in the app's language.
  final Map<String, String> Function() labels;

  /// A pause longer than this hides the bubble.
  final Duration pauseHideDelay;

  final BulleTimerFactory _timer;
  late final LyricFollower _follower;

  MediaItem? _item;
  BulleClock? _clock;
  bool _active = false;
  bool _foreground = true;
  bool _car = false;
  bool _pausedLong = false;
  Timer? _pauseTimer;
  String? _dismissedFor;

  String? _lyricsId;
  TimedLyrics? _lyrics;
  String? _loadingId;

  BubblePayload? _sentBubble;
  String? _sentLock;
  bool _disposed = false;

  /// What was last sent (tests).
  @visibleForTesting
  BubblePayload? get bubbleShown => _sentBubble;

  bool get _usable {
    final item = _item;
    return item != null &&
        _active &&
        _clock != null &&
        item.extras?['isLive'] != true;
  }

  bool get _bubbleWanted =>
      floating.value &&
      !_foreground &&
      _usable &&
      !_pausedLong &&
      _dismissedFor != _item!.id;

  bool get _lockWanted =>
      lockScreen.value && _usable && _clock!.playing && !_car;

  /// A new song (or none).
  void setItem(MediaItem? item) {
    if (item?.id != _item?.id) {
      _follower.stop();
      _lyrics = null;
      _lyricsId = null;
    }
    _item = item;
    _refresh();
  }

  /// The player's state. [active]: something is loaded (not idle).
  void setPlayback(BulleClock clock, {required bool active}) {
    _clock = clock;
    _active = active;
    if (clock.playing || !active) {
      _pauseTimer?.cancel();
      _pauseTimer = null;
      _pausedLong = false;
    } else {
      _pauseTimer ??= _timer(pauseHideDelay, () {
        _pausedLong = true;
        _refresh();
      });
    }
    _refresh();
  }

  /// The app is on screen (the bubble hides).
  void setForeground(bool value) {
    if (value == _foreground) return;
    _foreground = value;
    _refresh();
  }

  /// Android Auto: the car shows the real artist.
  void setCarConnected(bool value) {
    if (value == _car) return;
    _car = value;
    _refresh();
  }

  /// A setting changed. Turning the bubble on again brings it back for a
  /// song where it was closed.
  void settingsChanged() {
    if (!floating.value) _dismissedFor = null;
    _refresh();
  }

  /// The bubble was dropped on « Fermer »: hidden until the next song.
  void bubbleClosed(String mediaId) {
    _dismissedFor = mediaId.isEmpty ? _item?.id : mediaId;
    _sentBubble = null; // Android already removed it.
    _refresh();
  }

  void dispose() {
    _disposed = true;
    _pauseTimer?.cancel();
    _follower.stop();
    _apply(null);
  }

  void _refresh() {
    if (_disposed) return;
    final item = _item;
    if (!(_bubbleWanted || _lockWanted) || item == null) {
      _follower.stop();
      _apply(null);
      return;
    }
    if (_lyricsId != item.id) {
      _follower.stop();
      _apply(null);
      unawaited(_load(item));
      return;
    }
    final lyrics = _lyrics;
    if (lyrics == null) {
      _apply(null);
      return;
    }
    if (_follower.isFollowing) {
      _follower.update(_clock!);
    } else {
      _follower.follow(lyrics, _clock!);
    }
    // Shown or hidden without a new line (the app left the screen).
    _apply(_follower.current);
  }

  Future<void> _load(MediaItem item) async {
    if (_loadingId == item.id) return;
    _loadingId = item.id;
    TimedLyrics? found;
    try {
      found = await lyricsFor(item);
    } catch (_) {
      found = null;
    }
    if (_loadingId == item.id) _loadingId = null;
    if (_disposed || _item?.id != item.id) return;
    // Only lyrics with real times: lines spread over the song would lie.
    _lyrics = found != null && found.synced && found.lines.isNotEmpty
        ? found
        : null;
    _lyricsId = item.id;
    _refresh();
  }

  void _apply(LyricMoment? moment) {
    final item = _item;
    final bubble = moment != null && item != null && _bubbleWanted
        ? BubblePayload(
            mediaId: item.id,
            line: moment.line,
            next: moment.next,
            size: size.value,
          )
        : null;
    if (bubble != _sentBubble) {
      final hadBubble = _sentBubble != null;
      _sentBubble = bubble;
      if (bubble != null) {
        _call(channel.showBubble(bubble, labels()));
      } else if (hadBubble) {
        _call(channel.hideBubble());
      }
    }

    final line = moment != null && item != null && _lockWanted
        // Before the first line and in a gap: the artist, not a note.
        ? (moment.index < 0 || moment.line == bulleMusicNote
              ? null
              : moment.line)
        : null;
    final lock = line == null ? null : '${item!.id}\n$line';
    if (lock != _sentLock) {
      final hadLock = _sentLock != null;
      _sentLock = lock;
      if (line != null) {
        _call(channel.setLockLine(item!.id, line));
      } else if (hadLock) {
        _call(channel.clearLockLine());
      }
    }
  }

  void _call(Future<void> call) {
    unawaited(call.catchError((Object _) {}));
  }
}
