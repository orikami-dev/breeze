/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:musify/ongaku/sound/music_bounds.dart';

/// What the output button opened.
enum OutputSwitcher {
  /// The system's media output panel (Android 11 and later).
  system,

  /// The Bluetooth settings, where nothing better exists.
  bluetooth,

  /// Nothing could open.
  none,
}

/// Native side of the player (`OndeaPlayerBridge.kt` in the `ongaku_sound`
/// plugin, Android only).
class OndeaPlayerBridge {
  const OndeaPlayerBridge._();

  static const _channel = MethodChannel('ondea_player');

  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Opens the system's output switcher: phone, earbuds, a speaker...
  static Future<OutputSwitcher> showOutputSwitcher() async {
    if (!available) return OutputSwitcher.none;
    try {
      final opened = await _channel.invokeMethod<String>('showOutputSwitcher');
      return switch (opened) {
        'system' || 'panel' => OutputSwitcher.system,
        'bluetooth' => OutputSwitcher.bluetooth,
        _ => OutputSwitcher.none,
      };
    } on PlatformException {
      return OutputSwitcher.none;
    } on MissingPluginException {
      return OutputSwitcher.none;
    }
  }

  /// Loudness of the first ([tail] false) or last [span] of the song at
  /// [source] (a file path, a file URI or an HTTPS URL with its [headers]).
  static Future<AudioEnvelope?> envelope(
    String source, {
    Map<String, String>? headers,
    required bool tail,
    Duration span = const Duration(seconds: 30),
  }) async {
    if (!available) return null;
    final uri = Uri.tryParse(source);
    // Files and HTTPS only.
    if (uri == null ||
        !(uri.scheme == 'https' || uri.scheme == 'file' || uri.scheme == '')) {
      return null;
    }
    try {
      final map = await _channel
          .invokeMethod<Object?>('audioEnvelope', {
            'source': source,
            'headers': headers ?? const <String, String>{},
            'tail': tail,
            'spanMs': span.inMilliseconds,
            'windowMs': 50,
          })
          .timeout(const Duration(seconds: 25), onTimeout: () => null);
      return AudioEnvelope.fromMap(map);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
