/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart' show ongakuDefaultLanguageCode;
import 'package:musify/services/settings_manager.dart' show languageSetting;
import 'package:musify/utilities/language_utils.dart';
import 'package:ongaku_android/ongaku_android.dart';

/// Breeze 3.1: Android 13+'s « Langue des applis » and the app's own
/// « Langue » are one setting.
///
/// * A language chosen in Breeze is told to the system.
/// * A language chosen for Breeze in the system is taken by the app (at
///   start, and at once when the app is open).
/// * « Langue du système » chosen in the system, after a language was set
///   there, puts the app back on the phone's language.
/// * A language chosen in Breeze before 3.1 (the system knows none yet) is
///   told to the system once: the app's choice wins.
///
/// What the system was last seen with is remembered in `userNoBackup` (it
/// belongs to this phone, not to a backup).

/// The app's language code for a BCP 47 [tag] of the system (`fr-FR`,
/// `zh-Hans-CN`, the old `iw` and `in`), or null when Breeze has not that
/// language.
String? breezeAppLanguageOf(String? tag) {
  if (tag == null) return null;
  // The system gives a list ("fr-FR,en-US"): the first one counts.
  final first = tag.split(',').first.trim();
  if (first.isEmpty) return null;
  var code = first.split(RegExp('[-_]')).first.toLowerCase();
  code = const {'iw': 'he', 'in': 'id'}[code] ?? code;
  return appLanguages.contains(code) ? code : null;
}

enum BreezeAppLanguageAction {
  /// Both agree, or there is nothing to do (before Android 13).
  none,

  /// The system has a language for Breeze that the app has not: take it.
  adoptSystem,

  /// The app has a choice the system does not know: tell it.
  pushToSystem,

  /// The system went back to « Langue du système »: forget the app's
  /// choice and follow the phone.
  followDevice,
}

@immutable
class BreezeAppLanguageDecision {
  const BreezeAppLanguageDecision(this.action, [this.code]);
  final BreezeAppLanguageAction action;

  /// The language to take ([BreezeAppLanguageAction.adoptSystem]) or to
  /// tell ([BreezeAppLanguageAction.pushToSystem]).
  final String? code;

  @override
  bool operator ==(Object other) =>
      other is BreezeAppLanguageDecision &&
      other.action == action &&
      other.code == code;

  @override
  int get hashCode => Object.hash(action, code);

  @override
  String toString() => 'BreezeAppLanguageDecision(${action.name}, $code)';
}

/// What to do when the app starts or the system's languages change.
///
/// [systemTag]: the language set for Breeze in the system ('' for « Langue
/// du système », null before Android 13). [stored]: the language chosen in
/// Breeze (null: never chosen, the app follows the phone). [lastSeen]: the
/// system's value at the last look (null: never looked).
BreezeAppLanguageDecision breezeAppLanguageDecision({
  required String? systemTag,
  required String? stored,
  required String? lastSeen,
}) {
  const none = BreezeAppLanguageDecision(BreezeAppLanguageAction.none);
  if (systemTag == null) return none;
  if (systemTag.isNotEmpty) {
    final code = breezeAppLanguageOf(systemTag);
    // A language Breeze has not (set from adb, an old list): left alone.
    if (code == null || code == stored) return none;
    return BreezeAppLanguageDecision(BreezeAppLanguageAction.adoptSystem, code);
  }
  if (lastSeen != null && lastSeen.isNotEmpty) {
    return stored == null
        ? none
        : const BreezeAppLanguageDecision(BreezeAppLanguageAction.followDevice);
  }
  if (stored != null && appLanguages.contains(stored)) {
    return BreezeAppLanguageDecision(
      BreezeAppLanguageAction.pushToSystem,
      stored,
    );
  }
  return none;
}

/// The system's side (replaced in tests).
abstract class BreezeAppLanguagePlatform {
  const BreezeAppLanguagePlatform();

  /// See [OngakuAndroid.appLanguage].
  Future<String?> get();
  Future<bool> set(String tag);
}

class _AndroidAppLanguage extends BreezeAppLanguagePlatform {
  const _AndroidAppLanguage();

  @override
  Future<String?> get() async =>
      !kIsWeb && Platform.isAndroid ? OngakuAndroid.appLanguage() : null;

  @override
  Future<bool> set(String tag) async =>
      !kIsWeb && Platform.isAndroid && await OngakuAndroid.setAppLanguage(tag);
}

class BreezeAppLanguage with WidgetsBindingObserver {
  BreezeAppLanguage._();

  static final _instance = BreezeAppLanguage._();

  @visibleForTesting
  static BreezeAppLanguagePlatform platform = const _AndroidAppLanguage();

  static const _settingsKey = 'languageCode';
  static const _seenKey = 'breezeAppLanguageSeen';

  static void Function(Locale locale)? _apply;
  static Future<void> _queue = Future.value();

  static Box? get _settings =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;
  static Box? get _noBackup =>
      Hive.isBoxOpen('userNoBackup') ? Hive.box('userNoBackup') : null;

  /// At app start: looks once, then at every change of the system's
  /// languages. [apply] shows the app in a language (the app's state).
  static void start(void Function(Locale locale) apply) {
    final first = _apply == null;
    _apply = apply;
    if (first) WidgetsBinding.instance.addObserver(_instance);
    unawaited(sync());
  }

  @visibleForTesting
  static void resetForTests() {
    if (_apply != null) WidgetsBinding.instance.removeObserver(_instance);
    _apply = null;
    _queue = Future.value();
    platform = const _AndroidAppLanguage();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => unawaited(sync());

  /// Brings the app and the system together (see the top). One at a time;
  /// never throws.
  static Future<void> sync() => _queue = _queue.then((_) => _sync());

  static Future<void> _sync() async {
    try {
      final systemTag = await platform.get();
      if (systemTag == null) return;
      final stored = _settings?.get(_settingsKey);
      final decision = breezeAppLanguageDecision(
        systemTag: systemTag,
        stored: stored is String ? stored : null,
        lastSeen: _noBackup?.get(_seenKey) as String?,
      );
      var seen = systemTag;
      switch (decision.action) {
        case BreezeAppLanguageAction.none:
          break;
        case BreezeAppLanguageAction.adoptSystem:
          await _settings?.put(_settingsKey, decision.code);
          _show(getLocaleFromLanguageCode(decision.code));
        case BreezeAppLanguageAction.followDevice:
          await _settings?.delete(_settingsKey);
          _show(getLocaleFromLanguageCode(ongakuDefaultLanguageCode()));
        case BreezeAppLanguageAction.pushToSystem:
          if (await platform.set(decision.code!)) seen = decision.code!;
      }
      await _noBackup?.put(_seenKey, seen);
    } catch (e, stackTrace) {
      logger.log('Breeze app language', error: e, stackTrace: stackTrace);
    }
  }

  static void _show(Locale locale) {
    if (languageSetting == locale) return;
    final apply = _apply;
    if (apply != null) {
      apply(locale);
    } else {
      languageSetting = locale;
    }
  }

  /// A language was chosen in Breeze (the picker, a restored backup): the
  /// system is told, without waiting.
  static void pickedInApp(String code) => unawaited(chosenInApp(code));

  /// [pickedInApp], awaited. Never throws.
  static Future<void> chosenInApp(String code) =>
      _queue = _queue.then((_) async {
        try {
          final language = breezeAppLanguageOf(code);
          if (language == null) return;
          if (await platform.set(language)) {
            await _noBackup?.put(_seenKey, language);
          }
        } catch (e, stackTrace) {
          logger.log('Breeze app language', error: e, stackTrace: stackTrace);
        }
      });
}
