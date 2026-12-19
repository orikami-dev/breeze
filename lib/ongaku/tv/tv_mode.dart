/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: Android TV / Google TV. The same APK runs on a TV; this
/// tells the app it is on one (UiModeManager, through the small
/// `ongaku_android/tv` channel of `packages/ongaku_android`, TvChannel.kt),
/// so the shell switches to the 10-foot layout (`tv_shell.dart`) and the
/// remote can reach everything (`tv_focus.dart`). Phones and tablets never
/// see any of it.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/tv/tv_capabilities.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';

abstract final class BreezeTv {
  static const _channel = MethodChannel('ongaku_android/tv');

  /// True on a TV. False until the answer comes (a few milliseconds after
  /// start), and always false on phones, tablets and desktops.
  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);

  /// Text size on a TV. Breeze 3.1.1: 1 (1.12 before): the TV pages set
  /// their own 10-foot sizes, and the larger text filled the screen too
  /// much (Orikami, on a real TV).
  static const double textScale = 1;

  /// TV safe area (overscan): Android TV's 5 % of the screen, on a
  /// 960 x 540 dp screen.
  static const double safeHorizontal = 48;
  static const double safeVertical = 27;

  static bool _asked = false;
  static Future<void>? _detection;

  /// Asks Android once whether this is a TV. Breeze 3.1.1: every call gets
  /// the same answer's future, so a start-up step can wait for it before
  /// starting something a TV does not need (the car watch...).
  static Future<void> detect() {
    if (_asked) return _detection ?? Future<void>.value();
    _asked = true;
    return _detection = _ask();
  }

  static Future<void> _ask() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final isTv = await _channel.invokeMethod<bool>('isTv') ?? false;
      if (isTv) {
        logger.log('Breeze TV: 10-foot layout');
        // Breeze 3.1.1: a TV has little memory for pictures.
        BreezeTvMotion.applyImageBudget();
        active.value = true;
        // Breeze 3.1.1: what it can open (Settings hides the rest).
        unawaited(BreezeTvCapabilities.probe());
      }
    } on MissingPluginException {
      // Not registered (tests, another platform): a phone.
    } on PlatformException catch (e) {
      logger.log('Breeze TV: detection failed', error: e);
    }
  }

  /// Forces the TV mode (tests, captures).
  @visibleForTesting
  static void debugSet(bool value) {
    _asked = true;
    active.value = value;
  }
}
