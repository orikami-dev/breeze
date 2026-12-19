// Breeze 3.1: Breeze in Android 13+'s « Langue des applis », and one
// language setting between the system and the app.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/android/app_language.dart';
import 'package:musify/services/settings_manager.dart' show languageSetting;
import 'package:musify/utilities/language_utils.dart';

class _System extends BreezeAppLanguagePlatform {
  _System(this.tag);

  /// null: before Android 13.
  String? tag;
  final sets = <String>[];

  @override
  Future<String?> get() async => tag;

  @override
  Future<bool> set(String value) async {
    if (tag == null) return false;
    sets.add(value);
    tag = value;
    return true;
  }
}

BreezeAppLanguageDecision _decide(
  String? system,
  String? stored,
  String? seen,
) => breezeAppLanguageDecision(
  systemTag: system,
  stored: stored,
  lastSeen: seen,
);

void main() {
  const res = 'android/app/src/main/res';

  group('the list the system shows', () {
    test('is the app\'s own list of languages, exactly', () {
      final xml = File('$res/xml/locales_config.xml').readAsStringSync();
      final listed = RegExp(r'<locale\s+android:name="([^"]+)"')
          .allMatches(xml)
          .map((m) => m.group(1)!)
          .toList();
      expect(listed.toSet().length, listed.length, reason: 'no duplicate');
      expect(listed.toSet(), appLanguages);
      // And every one of them has its translation file.
      expect(
        AppLocalizations.supportedLocales.map((l) => l.languageCode).toSet(),
        appLanguages,
      );
      for (final code in listed) {
        expect(
          File('lib/localization/app_$code.arb').existsSync(),
          isTrue,
          reason: code,
        );
      }
    });

    test('is declared in the manifest', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:localeConfig="@xml/locales_config"'));
    });
  });

  test('the system\'s tags as the app\'s languages', () {
    expect(breezeAppLanguageOf('fr'), 'fr');
    expect(breezeAppLanguageOf('fr-FR'), 'fr');
    expect(breezeAppLanguageOf('fr-FR,en-US'), 'fr');
    expect(breezeAppLanguageOf('zh-Hans-CN'), 'zh');
    expect(breezeAppLanguageOf('pt_BR'), 'pt');
    expect(breezeAppLanguageOf('iw-IL'), 'he');
    expect(breezeAppLanguageOf('in-ID'), 'id');
    expect(breezeAppLanguageOf('EN-us'), 'en');
    expect(breezeAppLanguageOf('nl-NL'), isNull);
    expect(breezeAppLanguageOf(''), isNull);
    expect(breezeAppLanguageOf(null), isNull);
  });

  group('who follows whom', () {
    const none = BreezeAppLanguageDecision(BreezeAppLanguageAction.none);
    const follow = BreezeAppLanguageDecision(
      BreezeAppLanguageAction.followDevice,
    );
    BreezeAppLanguageDecision adopt(String code) =>
        BreezeAppLanguageDecision(BreezeAppLanguageAction.adoptSystem, code);
    BreezeAppLanguageDecision push(String code) =>
        BreezeAppLanguageDecision(BreezeAppLanguageAction.pushToSystem, code);

    test('before Android 13 nothing happens', () {
      expect(_decide(null, 'fr', null), none);
      expect(_decide(null, null, null), none);
    });

    test('nothing chosen anywhere: the phone\'s language, nothing to do', () {
      expect(_decide('', null, null), none);
      expect(_decide('', null, ''), none);
    });

    test('a language chosen in Breeze before 3.1 is told to the system', () {
      expect(_decide('', 'fr', null), push('fr'));
      expect(_decide('', 'fr', ''), push('fr'));
      // A stored code Breeze no longer has is not sent.
      expect(_decide('', 'xx', null), none);
    });

    test('a language chosen in the system is taken by the app', () {
      expect(_decide('de-DE', 'fr', 'fr'), adopt('de'));
      expect(_decide('de', null, null), adopt('de'));
      expect(_decide('de', null, ''), adopt('de'));
      // The same on both sides: nothing.
      expect(_decide('fr-FR', 'fr', 'fr'), none);
      expect(_decide('fr', 'fr', null), none);
      // A language Breeze has not is left alone.
      expect(_decide('nl-NL', 'fr', 'fr'), none);
    });

    test('« Langue du système » after a language: back to the phone\'s', () {
      expect(_decide('', 'de', 'de'), follow);
      expect(_decide('', 'de', 'de-DE'), follow);
      // Already following the phone.
      expect(_decide('', null, 'de'), none);
    });
  });

  group('the service', () {
    late Directory dir;
    final shown = <Locale>[];

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      dir = await Directory.systemTemp.createTemp('breeze_lang_');
      Hive.init(dir.path);
      await Hive.openBox('settings');
      await Hive.openBox('userNoBackup');
      shown.clear();
      languageSetting = const Locale('en');
    });

    tearDown(() async {
      BreezeAppLanguage.resetForTests();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    void start(_System system) {
      BreezeAppLanguage.platform = system;
      BreezeAppLanguage.start((locale) {
        languageSetting = locale;
        shown.add(locale);
      });
    }

    test('the app\'s earlier choice goes to the system, once', () async {
      await Hive.box('settings').put('languageCode', 'fr');
      languageSetting = const Locale('fr');
      final system = _System('');
      start(system);
      await BreezeAppLanguage.sync();
      expect(system.sets, ['fr']);
      expect(shown, isEmpty);
      await BreezeAppLanguage.sync();
      expect(system.sets, ['fr']);
    });

    test('the system\'s choice is taken, kept, and shown at once', () async {
      await Hive.box('settings').put('languageCode', 'fr');
      languageSetting = const Locale('fr');
      final system = _System('fr');
      start(system);
      await BreezeAppLanguage.sync();
      expect(shown, isEmpty);

      // Settings > Apps > Breeze > Language > Deutsch, the app open.
      system.tag = 'de-DE';
      TestWidgetsFlutterBinding.instance.handleLocaleChanged();
      await BreezeAppLanguage.sync();
      expect(shown, [const Locale('de')]);
      expect(Hive.box('settings').get('languageCode'), 'de');
      expect(system.sets, isEmpty, reason: 'the system is not told back');

      // Then « Langue du système »: the stored choice goes.
      system.tag = '';
      await BreezeAppLanguage.sync();
      expect(Hive.box('settings').get('languageCode'), isNull);
      expect(system.sets, isEmpty);
      expect(shown.length, 2);
      // And it stays that way (no push of an old choice).
      await BreezeAppLanguage.sync();
      expect(system.sets, isEmpty);
    });

    test('a language picked in Breeze is told to the system', () async {
      final system = _System('');
      start(system);
      await BreezeAppLanguage.sync();
      await Hive.box('settings').put('languageCode', 'ja');
      await BreezeAppLanguage.chosenInApp('ja');
      expect(system.sets, ['ja']);
      // The system's change comes back: nothing more happens.
      await BreezeAppLanguage.sync();
      expect(system.sets, ['ja']);
      expect(shown, isEmpty);
      expect(Hive.box('settings').get('languageCode'), 'ja');
    });

    test('before Android 13: the app\'s setting alone, no error', () async {
      await Hive.box('settings').put('languageCode', 'fr');
      final system = _System(null);
      start(system);
      await BreezeAppLanguage.sync();
      await BreezeAppLanguage.chosenInApp('de');
      expect(system.sets, isEmpty);
      expect(shown, isEmpty);
      expect(Hive.box('settings').get('languageCode'), 'fr');
      expect(Hive.box('userNoBackup').get('breezeAppLanguageSeen'), isNull);
    });

    test('a system that throws changes nothing', () async {
      await Hive.box('settings').put('languageCode', 'fr');
      BreezeAppLanguage.platform = _Broken();
      BreezeAppLanguage.start(shown.add);
      await BreezeAppLanguage.sync();
      await BreezeAppLanguage.chosenInApp('de');
      expect(shown, isEmpty);
      expect(Hive.box('settings').get('languageCode'), 'fr');
    });
  });
}

class _Broken extends BreezeAppLanguagePlatform {
  @override
  Future<String?> get() async => throw StateError('no channel');
  @override
  Future<bool> set(String tag) async => throw StateError('no channel');
}
