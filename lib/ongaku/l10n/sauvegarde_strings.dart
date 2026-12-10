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
import 'package:musify/ongaku/sauvegarde/auto_backup_logic.dart';

/// Strings of « Sauvegarde automatique » (Breeze 2.5). Kept out of
/// upstream's ARB files; falls back to English.
class SauvegardeStrings {
  const SauvegardeStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static SauvegardeStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static SauvegardeStrings forLanguage(String code) => _all.containsKey(code)
      ? SauvegardeStrings._(code, _all[code]!)
      : SauvegardeStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  bool get _french => language == 'fr';

  String get section => _t('section');
  String get automatic => _t('automatic');
  String automaticBody(AutoBackupFrequency frequency) =>
      _t('automaticBody').replaceAll('{when}', frequencyLower(frequency));
  String get folder => _t('folder');
  String get chooseFolder => _t('chooseFolder');
  String get frequency => _t('frequency');
  String frequencyLabel(AutoBackupFrequency f) => _t('freq_${f.name}');
  String frequencyLower(AutoBackupFrequency f) => _t('freqLow_${f.name}');
  String get keep => _t('keep');
  String keepLabel(int count) =>
      _t('keepLabel').replaceAll('{count}', '$count');
  String get last => _t('last');
  String get lastNever => _t('lastNever');
  String lastLine(String date, int bytes) =>
      _t('lastLine')
          .replaceAll('{date}', date)
          .replaceAll('{size}', autoBackupSizeLabel(bytes, french: _french));
  String get now => _t('now');
  String get done => _t('done');
  String get failed => _t('failed');
  String get unreachable => _t('unreachable');
  String get unreachableBody => _t('unreachableBody');
  String get chooseAgain => _t('chooseAgain');
  String get notSupported => _t('notSupported');
  String get found => _t('found');
  String foundBody(int count) =>
      _t(count == 1 ? 'foundBodyOne' : 'foundBody')
          .replaceAll('{count}', '$count');
  String get foundTitle => _t('foundTitle');
  String get noneFound => _t('noneFound');
  String sizeLabel(int bytes) => autoBackupSizeLabel(bytes, french: _french);
  String get channelName => _t('channelName');
  String get channelDescription => _t('channelDescription');
  String get notifyTitle => _t('notifyTitle');
  String get notifyBody => _t('notifyBody');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'section': 'Automatic Backup',
      'automatic': 'Automatic Backup',
      'automaticBody': '{when}, while the app is open or playing.',
      'folder': 'Folder',
      'chooseFolder': 'Choose a folder',
      'frequency': 'Frequency',
      'freq_daily': 'Every day',
      'freq_weekly': 'Every week',
      'freq_monthly': 'Every month',
      'freqLow_daily': 'Every day',
      'freqLow_weekly': 'Every week',
      'freqLow_monthly': 'Every month',
      'keep': 'Keep',
      'keepLabel': '{count} backups',
      'last': 'Last automatic backup',
      'lastNever': 'Not yet',
      'lastLine': '{date} · {size}',
      'now': 'Back Up Now',
      'done': 'Backup saved in the folder.',
      'failed': 'The backup could not be saved.',
      'unreachable': 'Folder unavailable',
      'unreachableBody': 'Choose it again, or another one.',
      'chooseAgain': 'Choose',
      'notSupported': 'Not available on this device.',
      'found': 'Automatic backups',
      'foundBody': '{count} in the folder',
      'foundBodyOne': '1 in the folder',
      'foundTitle': 'Choose a backup',
      'noneFound': 'No automatic backup in the folder.',
      'channelName': 'Backup',
      'channelDescription': 'When the automatic backup cannot be saved.',
      'notifyTitle': 'Automatic backup paused',
      'notifyBody': 'The backup folder is unavailable.',
    },
    'fr': {
      'section': 'Sauvegarde automatique',
      'automatic': 'Sauvegarde automatique',
      'automaticBody': "{when}, quand l'app est ouverte ou joue.",
      'folder': 'Dossier',
      'chooseFolder': 'Choisir un dossier',
      'frequency': 'Fréquence',
      'freq_daily': 'Chaque jour',
      'freq_weekly': 'Chaque semaine',
      'freq_monthly': 'Chaque mois',
      'freqLow_daily': 'Chaque jour',
      'freqLow_weekly': 'Chaque semaine',
      'freqLow_monthly': 'Chaque mois',
      'keep': 'À conserver',
      'keepLabel': '{count} sauvegardes',
      'last': 'Dernière automatique',
      'lastNever': 'Pas encore',
      'lastLine': '{date} · {size}',
      'now': 'Sauvegarder maintenant',
      'done': 'Sauvegarde enregistrée dans le dossier.',
      'failed': "La sauvegarde n'a pas pu être enregistrée.",
      'unreachable': 'Dossier inaccessible',
      'unreachableBody': 'Choisissez-le à nouveau, ou un autre.',
      'chooseAgain': 'Choisir',
      'notSupported': 'Indisponible sur cet appareil.',
      'found': 'Sauvegardes automatiques',
      'foundBody': '{count} dans le dossier',
      'foundBodyOne': '1 dans le dossier',
      'foundTitle': 'Choisir une sauvegarde',
      'noneFound': 'Aucune sauvegarde automatique dans le dossier.',
      'channelName': 'Sauvegarde',
      'channelDescription':
          "Quand la sauvegarde automatique ne peut pas s'enregistrer.",
      'notifyTitle': 'Sauvegarde automatique en pause',
      'notifyBody': 'Le dossier de sauvegarde est inaccessible.',
    },
  };
}
