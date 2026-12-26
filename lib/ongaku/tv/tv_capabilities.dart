/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1: what this TV can open, asked once from Android (TvChannel.kt,
/// `capabilities`): many TVs have no file picker, no web browser and no
/// share sheet, and a row that leads to one of them does nothing there.
/// Unknown (not asked yet, a phone, an older plugin): everything is there.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:musify/main.dart' show logger;

abstract final class BreezeTvCapabilities {
  static const _channel = MethodChannel('ongaku_android/tv');

  /// Android's file picker: open a file and save one (backup file).
  static final ValueNotifier<bool> documents = ValueNotifier<bool>(true);

  /// Choosing a folder (automatic backup, cloud folder synchro).
  static final ValueNotifier<bool> folders = ValueNotifier<bool>(true);

  /// A web browser for https links (GitHub, the sponsors).
  static final ValueNotifier<bool> browser = ValueNotifier<bool>(true);

  /// Android's share sheet (« Partager la sauvegarde »).
  static final ValueNotifier<bool> share = ValueNotifier<bool>(true);

  /// Breeze 3.3: Cirrus is there (Orikami's TV video app): the player gets
  /// its « Clip » button. Unknown: no button.
  static final ValueNotifier<bool> clips = ValueNotifier<bool>(false);

  /// All of them, to rebuild what depends on them.
  static final Listenable changes = Listenable.merge([
    documents,
    folders,
    browser,
    share,
  ]);

  static bool _asked = false;

  /// Asks Android once (a TV only: a phone has them all).
  static Future<void> probe() async {
    if (_asked) return;
    _asked = true;
    await _ask();
  }

  /// Breeze 3.3: again, for an app installed since (the player opens).
  static Future<void> refresh() => _asked ? _ask() : probe();

  static Future<void> _ask() async {
    try {
      final answer = await _channel.invokeMapMethod<String, Object?>(
        'capabilities',
      );
      if (answer == null) return;
      bool read(String key) => answer[key] is! bool || answer[key]! as bool;
      documents.value = read('documents');
      folders.value = read('folders');
      browser.value = read('browser');
      share.value = read('share');
      clips.value = answer['clips'] == true;
      logger.log(
        'Breeze TV: documents ${documents.value}, folders ${folders.value}, '
        'browser ${browser.value}, share ${share.value}, '
        'clips ${clips.value}',
      );
    } on MissingPluginException {
      // Tests, another platform: unknown, so everything shows.
    } on PlatformException catch (e) {
      logger.log('Breeze TV: capabilities unknown', error: e);
    }
  }

  /// Sets them (tests, captures).
  @visibleForTesting
  static void debugSet({
    bool documents = true,
    bool folders = true,
    bool browser = true,
    bool share = true,
    bool clips = false,
  }) {
    _asked = true;
    BreezeTvCapabilities.documents.value = documents;
    BreezeTvCapabilities.folders.value = folders;
    BreezeTvCapabilities.browser.value = browser;
    BreezeTvCapabilities.share.value = share;
    BreezeTvCapabilities.clips.value = clips;
  }
}
