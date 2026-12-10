/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: what the lyrics outside the app ask of Android, behind one
/// interface so the logic is tested with a fake.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:ongaku_android/ongaku_android.dart';

/// What the bubble shows (sent only when it changes).
@immutable
class BubblePayload {
  const BubblePayload({
    required this.mediaId,
    required this.line,
    required this.next,
    required this.size,
  });

  final String mediaId;
  final String line;
  final String next;

  /// `small`, `medium` or `large`.
  final String size;

  @override
  bool operator ==(Object other) =>
      other is BubblePayload &&
      other.mediaId == mediaId &&
      other.line == line &&
      other.next == next &&
      other.size == size;

  @override
  int get hashCode => Object.hash(mediaId, line, next, size);

  @override
  String toString() => 'BubblePayload($mediaId, $line / $next, $size)';
}

abstract class BulleChannel {
  Future<bool> canDrawOverlays();
  Future<bool> openOverlaySettings();
  Future<void> showBubble(BubblePayload payload, Map<String, String> labels);
  Future<void> hideBubble();

  /// The lock screen's second line becomes [line] for the song [mediaId].
  Future<void> setLockLine(String mediaId, String line);

  /// The lock screen shows the artist again.
  Future<void> clearLockLine();

  void listen({
    required void Function(String mediaId) onClosed,
    required void Function() onOpenPlayer,
  });
}

/// The real one: the bubble is drawn by `packages/ongaku_android`, the lock
/// screen line is set by the media session (`packages/audio_service`,
/// `BreezeLockLyrics.java`).
class AndroidBulleChannel implements BulleChannel {
  const AndroidBulleChannel();

  static const _lock = MethodChannel('breeze/lock_lyrics');

  @override
  Future<bool> canDrawOverlays() => BreezeLyricsBubble.canDrawOverlays();

  @override
  Future<bool> openOverlaySettings() =>
      BreezeLyricsBubble.openOverlaySettings();

  @override
  Future<void> showBubble(BubblePayload payload, Map<String, String> labels) =>
      BreezeLyricsBubble.show(
        mediaId: payload.mediaId,
        line: payload.line,
        next: payload.next,
        size: payload.size,
        labels: labels,
      );

  @override
  Future<void> hideBubble() => BreezeLyricsBubble.hide();

  @override
  Future<void> setLockLine(String mediaId, String line) =>
      _lock.invokeMethod<void>('setLine', {'mediaId': mediaId, 'line': line});

  @override
  Future<void> clearLockLine() => _lock.invokeMethod<void>('clear');

  @override
  void listen({
    required void Function(String mediaId) onClosed,
    required void Function() onOpenPlayer,
  }) =>
      BreezeLyricsBubble.listen(onClosed: onClosed, onOpenPlayer: onOpenPlayer);
}
