/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:musify/ongaku/radio/radio_station.dart' show cleanRadioText;

/// Android's speech recognition screen, through the small Kotlin channel in
/// `android/app/src/main/kotlin/com/orikami/ongaku/voice/`. Nothing is
/// recorded by the app itself: the phone's recognition service listens and
/// gives back the text.
abstract final class OndeaVoiceSearch {
  static const _channel = MethodChannel('ondea/voice_search');

  static Future<bool>? _available;

  /// Forces [isAvailable] in tests.
  @visibleForTesting
  static bool? debugAvailable;

  /// Whether a speech recognition service is installed (Android only).
  static Future<bool> isAvailable() {
    final forced = debugAvailable;
    if (forced != null) return Future.value(forced);
    if (kIsWeb || !Platform.isAndroid) return Future.value(false);
    return _available ??= _check();
  }

  static Future<bool> _check() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      // The channel is registered once the app's screen exists: ask again
      // next time.
      _available = null;
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the recognition screen; the words heard, or null when cancelled.
  static Future<String?> listen({String? languageTag, String? prompt}) async {
    try {
      final text = await _channel.invokeMethod<String>('listen', {
        'language': languageTag,
        'prompt': prompt,
      });
      return cleanRadioText(text, max: 200);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
