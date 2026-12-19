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

/// Breeze 2.5 « Appareils audio »: the native side (`CasqueBridge.kt`), on
/// its own channel.
class BreezeCasqueNative {
  const BreezeCasqueNative._();

  static const _channel = MethodChannel('ongaku_android/casque');

  /// `mode` (AudioManager's: 0 normal, else a call or a ring) and
  /// `musicActive` (some music plays on the phone).
  static Future<Map<String, Object?>> audioStatus() async =>
      Map<String, Object?>.from(
        await _channel.invokeMethod<Map<Object?, Object?>>('audioStatus') ??
            const {},
      );

  /// True, once, when a Bluetooth audio connection started the app a
  /// moment ago (see `CasqueConnectReceiver`).
  static Future<bool> takeWake() async =>
      await _channel.invokeMethod<bool>('takeWake') ?? false;

  /// Turns the receiver of Bluetooth audio connections on or off (off
  /// when the app is installed). Returns whether it is on.
  static Future<bool> setBackgroundConnect({required bool enabled}) async =>
      await _channel.invokeMethod<bool>('setBackgroundConnect', {
        'enabled': enabled,
      }) ??
      false;

  /// Breeze 3.1: before a song starts by itself, the playback service
  /// goes to the foreground (`PlaybackStart.kt`). False when Android
  /// refused: « Touchez pour lancer la lecture » is shown, nothing plays.
  static Future<bool> prepareToPlay() async =>
      await _channel.invokeMethod<bool>('prepareToPlay') ?? true;

  /// Nothing starts after all: the service leaves the foreground it took
  /// when the connection arrived.
  static Future<void> releasePlayStart() =>
      _channel.invokeMethod<void>('releasePlayStart');

  /// Whether « Batterie non restreinte » is worth showing: the option is
  /// [enabled], the phone runs Android 12 or later and the user has not
  /// done it yet.
  static Future<bool> batteryHint({required bool enabled}) async =>
      await _channel.invokeMethod<bool>('batteryHint', {'enabled': enabled}) ??
      false;
}
