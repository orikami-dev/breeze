/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1: what the device can do for playback, asked once at start
/// (`ongaku_sound`'s channel):
///
/// * [BreezePlaybackDevice.equalizerAvailable]: whether the player's
///   equalizer (Android's Equalizer effect) exists. False on the owner's
///   2021 Philips Android TV, where every band change threw. Null until
///   known. Settings hide or disable the equalizer when it is false.
/// * [BreezePlaybackDevice.slow]: a TV or a « low RAM » device. Stream
///   lookups get longer time limits there and the songs ahead are looked up
///   one at a time (`stream_resolve.dart`).
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

abstract final class BreezePlaybackDevice {
  /// Last answer, kept so the next start knows at once.
  static const _storeKey = 'breezeEqualizerAvailable';

  /// Whether the player's equalizer exists here. Null: not known yet
  /// (then the app behaves as before: it tries).
  static final ValueNotifier<bool?> equalizerAvailable = ValueNotifier<bool?>(
    _stored(),
  );

  static bool _lowRam = false;
  static bool _started = false;

  /// A TV or a « low RAM » device: slower to look up streams.
  static bool get slow => BreezeTv.active.value || _lowRam;

  /// True only when the equalizer is known to be missing.
  static bool get equalizerMissing => equalizerAvailable.value == false;

  static bool? _stored() {
    try {
      if (!Hive.isBoxOpen('settings')) return null;
      final value = Hive.box('settings').get(_storeKey);
      return value is bool ? value : null;
    } catch (_) {
      return null;
    }
  }

  /// Asks Android (once per start). Off Android: nothing changes.
  /// [android] stands for the platform in tests.
  static Future<void> start({@visibleForTesting bool? android}) async {
    if (_started) return;
    _started = true;
    if (!(android ?? (!kIsWeb && Platform.isAndroid))) return;
    try {
      _lowRam = await OngakuSound.isLowRamDevice();
      final available = await OngakuSound.equalizerAvailable();
      _setEqualizer(available);
    } on MissingPluginException {
      // Tests, another platform.
    } on PlatformException catch (e) {
      logger.log('Breeze device: capabilities unknown', error: e.code);
    }
  }

  static void _setEqualizer(bool available) {
    if (equalizerAvailable.value != available) {
      logger.log('Breeze device: equalizer available=$available');
    }
    equalizerAvailable.value = available;
    try {
      if (Hive.isBoxOpen('settings')) {
        unawaited(Hive.box('settings').put(_storeKey, available));
      }
    } catch (_) {}
  }

  /// Sets the answers (tests).
  @visibleForTesting
  static void debugSet({bool? equalizer, bool lowRam = false}) {
    _started = true;
    _lowRam = lowRam;
    equalizerAvailable.value = equalizer;
  }

  /// Forgets everything (tests).
  @visibleForTesting
  static void debugReset() {
    _started = false;
    _lowRam = false;
    equalizerAvailable.value = null;
  }
}
