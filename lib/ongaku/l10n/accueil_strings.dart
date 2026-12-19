/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';

/// Strings of Breeze 3.1 « accueil » (the one « Synchro » entry). Kept out
/// of upstream's ARB files; falls back to English.
class AccueilStrings {
  const AccueilStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static AccueilStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static AccueilStrings forLanguage(String code) => _all.containsKey(code)
      ? AccueilStrings._(code, _all[code]!)
      : AccueilStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get sync => _t('sync');
  String get syncOff => _t('syncOff');
  String syncOn(List<String> ways) =>
      _t('syncOn').replaceAll('{ways}', ways.join(', '));
  String get wifi => _t('wifi');
  String get wifiWhen => _t('wifiWhen');
  String get cloud => _t('cloud');
  String get cloudWhen => _t('cloudWhen');
  String get on => _t('on');
  String get off => _t('off');
  String last(String date) => _t('last').replaceAll('{date}', date);
  String get wifiShort => _t('wifiShort');
  String get cloudShort => _t('cloudShort');
  String get noSongs => _t('noSongs');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'sync': 'Sync',
      'syncOff': 'Between your devices, over Wi-Fi or a cloud folder.',
      'syncOn': 'On: {ways}',
      'wifi': 'Over Wi-Fi',
      'wifiWhen': 'Same Wi-Fi, both devices open.',
      'cloud': 'Through a Cloud Folder',
      'cloudWhen': 'A folder such as Google Drive, any time.',
      'on': 'On',
      'off': 'Off',
      'last': 'Last sync: {date}',
      'wifiShort': 'Wi-Fi',
      'cloudShort': 'cloud',
      'noSongs': 'No Songs Yet',
    },
    'fr': {
      'sync': 'Synchro',
      'syncOff': 'Entre vos appareils, en Wi-Fi ou par un dossier cloud.',
      'syncOn': 'Activée : {ways}',
      'wifi': 'En Wi-Fi',
      'wifiWhen': 'Même Wi-Fi, les deux appareils ouverts.',
      'cloud': 'Par un dossier cloud',
      'cloudWhen': 'Un dossier comme Google Drive, à tout moment.',
      'on': 'Activée',
      'off': 'Désactivée',
      'last': 'Dernière synchro : {date}',
      'wifiShort': 'Wi-Fi',
      'cloudShort': 'cloud',
      'noSongs': 'Aucun titre',
    },
  };
}
