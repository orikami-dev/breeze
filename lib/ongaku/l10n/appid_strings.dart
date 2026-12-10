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

/// Strings of « Importer depuis l'ancienne app » (Breeze 2.2 or Ongaku into
/// Breeze 2.3). Kept out of upstream's ARB files; falls back to English.
class AppIdStrings {
  const AppIdStrings._(this._values);

  final Map<String, String> _values;

  static AppIdStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static AppIdStrings forLanguage(String code) =>
      AppIdStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get entry => _t('entry');
  String get entryBody => _t('entryBody');
  String get section => _t('section');
  String get breezeSteps => _t('breezeSteps');
  String get ongakuSteps => _t('ongakuSteps');
  String get noDownloads => _t('noDownloads');
  String get open => _t('open');
  String get notOpened => _t('notOpened');
  String get chooseFile => _t('chooseFile');
  String get chooseFileBody => _t('chooseFileBody');
  String get chooseFiles => _t('chooseFiles');
  String get chooseFilesBody => _t('chooseFilesBody');
  String get breezeWelcomeTitle => _t('breezeWelcomeTitle');
  String get breezeWelcomeBody => _t('breezeWelcomeBody');
  String get ongakuWelcomeTitle => _t('ongakuWelcomeTitle');
  String get ongakuWelcomeBody => _t('ongakuWelcomeBody');
  String get welcomeImport => _t('welcomeImport');
  String get welcomeLater => _t('welcomeLater');

  static const _all = <String, Map<String, String>>{
    'en': {
      'entry': 'Import from Old App',
      'entryBody': 'Your Breeze or Ongaku library.',
      'section': 'From the Old App',
      'breezeSteps':
          'In the old app, open Settings > Backup and Restore > Export '
          'Library. Then choose the file here.',
      'ongakuSteps':
          'In Ongaku, open Settings > "Backup user data" and save both files '
          '(user.hive and settings.hive). Then choose both here.',
      'noDownloads': 'Downloads are not carried over.',
      'open': 'Open Old App',
      'notOpened': "Can't open the old app",
      'chooseFile': 'Choose the File…',
      'chooseFileBody': 'The .ondea file you exported.',
      'chooseFiles': 'Choose the Files…',
      'chooseFilesBody': 'Both .hive files, or a backup file.',
      'breezeWelcomeTitle': 'Already Using Breeze?',
      'breezeWelcomeBody':
          'This version replaces the old app. Bring your library over in two '
          'steps.',
      'ongakuWelcomeTitle': 'Coming from Ongaku?',
      'ongakuWelcomeBody':
          'Breeze replaces Ongaku. Bring your library over in two steps.',
      'welcomeImport': 'Import',
      'welcomeLater': 'Later',
    },
    'fr': {
      'entry': 'Importer depuis l\'ancienne app',
      'entryBody': 'Votre bibliothèque Breeze ou Ongaku.',
      'section': 'Depuis l\'ancienne app',
      'breezeSteps':
          'Dans l\'ancienne app, ouvrez Paramètres > Sauvegarde et '
          'restauration > Exporter la bibliothèque. Puis choisissez le '
          'fichier ici.',
      'ongakuSteps':
          'Dans Ongaku, ouvrez Paramètres > « Sauvegarder les données '
          'utilisateur » et enregistrez les deux fichiers (user.hive et '
          'settings.hive). Puis choisissez-les ici.',
      'noDownloads': 'Les téléchargements ne sont pas transférés.',
      'open': 'Ouvrir l\'ancienne app',
      'notOpened': 'Impossible d\'ouvrir l\'ancienne app.',
      'chooseFile': 'Choisir le fichier…',
      'chooseFileBody': 'Le fichier .ondea exporté.',
      'chooseFiles': 'Choisir les fichiers…',
      'chooseFilesBody':
          'Les deux fichiers .hive, ou un fichier de sauvegarde.',
      'breezeWelcomeTitle': 'Vous utilisiez déjà Breeze ?',
      'breezeWelcomeBody':
          'Cette version remplace l\'ancienne app. Récupérez votre '
          'bibliothèque en deux étapes.',
      'ongakuWelcomeTitle': 'Vous utilisiez Ongaku ?',
      'ongakuWelcomeBody':
          'Breeze succède à Ongaku. Récupérez votre bibliothèque en deux '
          'étapes.',
      'welcomeImport': 'Importer',
      'welcomeLater': 'Plus tard',
    },
  };
}
