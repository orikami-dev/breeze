/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';

/// Breeze 3.0 « Diffuser »: the native locks (`BreezeCastLocks.kt`), on
/// their own channel. Both calls do nothing where the channel is missing
/// (desktop, tests).
class BreezeCastNative {
  const BreezeCastNative._();

  static const _channel = MethodChannel('ongaku_android/diffuser');

  /// Lets multicast packets in while searching for TVs and speakers.
  static Future<void> setMulticast({required bool on}) =>
      _call('multicast', on);

  /// Keeps the phone awake (CPU, Wi-Fi) while a TV or speaker plays.
  static Future<void> setCasting({required bool on}) => _call('casting', on);

  static Future<void> _call(String method, bool on) async {
    try {
      await _channel.invokeMethod<bool>(method, {'on': on});
    } on MissingPluginException {
      // Not Android.
    } on PlatformException {
      // Nothing to do: discovery and casting work, only less reliably.
    }
  }
}
