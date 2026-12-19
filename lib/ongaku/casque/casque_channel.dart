/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: what « Appareils audio » asks of Android, behind one
/// interface so the logic is tested with a fake.
library;

import 'package:flutter/foundation.dart';
import 'package:ongaku_android/casque.dart';
import 'package:permission_handler/permission_handler.dart';

/// What Android's audio does right now.
@immutable
class CasqueAudioStatus {
  const CasqueAudioStatus({this.mode = 0, this.otherMusic = false});

  /// `AudioManager.getMode()`: 0 is normal, anything else a call or a ring.
  final int mode;

  /// Music plays (asked while Breeze does not play: another app's).
  final bool otherMusic;
}

abstract class CasqueChannel {
  Future<CasqueAudioStatus> audioStatus();

  /// True, once, when a Bluetooth connection just started the app.
  Future<bool> takeWake();

  /// Lets Bluetooth connections start the app (or not any more). Returns
  /// what is in place.
  Future<bool> setBackgroundConnect({required bool enabled});

  /// Android's « Appareils à proximité » (always true before Android 12).
  Future<bool> bluetoothAllowed();
  Future<bool> requestBluetooth();

  /// Breeze 3.1: to call before a song starts by itself. Android 15 mutes
  /// an app that is neither on screen nor running its playback service in
  /// the foreground, so the service goes there first. False: Android
  /// refused it, the user sees « Touchez pour lancer la lecture », and
  /// nothing must be played.
  Future<bool> prepareToPlay();

  /// Nothing starts after all (see [prepareToPlay]).
  Future<void> releasePlayStart();

  /// Whether to show « Batterie non restreinte » while « Même app
  /// fermée » is [enabled].
  Future<bool> batteryHint({required bool enabled});
}

/// The real one (`CasqueBridge.kt` in packages/ongaku_android).
class AndroidCasqueChannel implements CasqueChannel {
  const AndroidCasqueChannel();

  @override
  Future<CasqueAudioStatus> audioStatus() async {
    final status = await BreezeCasqueNative.audioStatus();
    return CasqueAudioStatus(
      mode: status['mode'] is int ? status['mode']! as int : 0,
      otherMusic: status['musicActive'] == true,
    );
  }

  @override
  Future<bool> takeWake() => BreezeCasqueNative.takeWake();

  @override
  Future<bool> setBackgroundConnect({required bool enabled}) =>
      BreezeCasqueNative.setBackgroundConnect(enabled: enabled);

  @override
  Future<bool> bluetoothAllowed() => Permission.bluetoothConnect.isGranted;

  @override
  Future<bool> requestBluetooth() async =>
      (await Permission.bluetoothConnect.request()).isGranted;

  @override
  Future<bool> prepareToPlay() => BreezeCasqueNative.prepareToPlay();

  @override
  Future<void> releasePlayStart() => BreezeCasqueNative.releasePlayStart();

  @override
  Future<bool> batteryHint({required bool enabled}) =>
      BreezeCasqueNative.batteryHint(enabled: enabled);
}
