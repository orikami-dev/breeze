/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';

/// Breeze 2.2 strings of the listening comforts: smart sleep timer, pause
/// and resume fades, playlist export, recently played. Kept out of
/// upstream's ARB files; falls back to English.
class LectureStrings {
  const LectureStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static LectureStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static LectureStrings forLanguage(String code) => _all.containsKey(code)
      ? LectureStrings._(code, _all[code]!)
      : LectureStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Sleep timer.
  String get sleepEndOfSong => _t('sleepEndOfSong');
  String get sleepEndOfList => _t('sleepEndOfList');
  String get sleepEndOfListLong => _t('sleepEndOfListLong');
  String get sleepAtListEnd => _t('sleepAtListEnd');
  String get sleepListShort => _t('sleepListShort');
  String get sleepOther => _t('sleepOther');
  String get sleepStart => _t('sleepStart');
  String get sleepPlusFive => _t('sleepPlusFive');
  String get sleepCancel => _t('sleepCancel');
  String get sleepExtended => _t('sleepExtended');
  String sleepLeft(String time) => _t('sleepLeft').replaceAll('{t}', time);
  String get less => _t('less');
  String get more => _t('more');

  // Pause and resume fades.
  String get pauseFades => _t('pauseFades');
  String get pauseFadesDescription => _t('pauseFadesDescription');

  // Export.
  String get export => _t('export');
  String get exportM3u => _t('exportM3u');
  String get exportM3uDescription => _t('exportM3uDescription');
  String get exportCsv => _t('exportCsv');
  String get exportCsvDescription => _t('exportCsvDescription');
  String get exportShare => _t('exportShare');
  String get exportSave => _t('exportSave');
  String get exportSaved => _t('exportSaved');
  String get exportFailed => _t('exportFailed');
  String get exportEmpty => _t('exportEmpty');

  // Recently played.
  String get recent => _t('recent');
  String get recentTitle => _t('recentTitle');
  String get recentEmpty => _t('recentEmpty');

  static const _all = <String, Map<String, String>>{
    'en': {
      'sleepEndOfSong': 'End of song',
      'sleepEndOfList': 'End of list',
      'sleepEndOfListLong': 'End of the album or playlist',
      'sleepAtListEnd': 'Stops after this list',
      'sleepListShort': 'List',
      'sleepOther': 'Other',
      'sleepStart': 'Start',
      'sleepPlusFive': '+5 min',
      'sleepCancel': 'Cancel',
      'sleepExtended': '5 more minutes',
      'sleepLeft': '{t} left',
      'less': 'Less',
      'more': 'More',
      'pauseFades': 'Pause fade',
      'pauseFadesDescription': 'Sound fades on pause and play.',
      'export': 'Export',
      'exportM3u': 'M3U playlist',
      'exportM3uDescription': 'For other music players.',
      'exportCsv': 'CSV table',
      'exportCsvDescription': 'For a spreadsheet.',
      'exportShare': 'Share',
      'exportSave': 'Save to a folder',
      'exportSaved': 'Playlist exported',
      'exportFailed': 'Export failed',
      'exportEmpty': 'This playlist is empty',
      'recent': 'Recent',
      'recentTitle': 'Recently played',
      'recentEmpty': 'Nothing played yet',
    },
    'fr': {
      'sleepEndOfSong': 'Fin du titre',
      'sleepEndOfList': 'Fin de la liste',
      'sleepEndOfListLong': "Fin de l'album ou de la playlist",
      'sleepAtListEnd': 'Arrêt après cette liste',
      'sleepListShort': 'Liste',
      'sleepOther': 'Autre',
      'sleepStart': 'Lancer',
      'sleepPlusFive': '+5 min',
      'sleepCancel': 'Annuler',
      'sleepExtended': '5 minutes de plus',
      'sleepLeft': 'Encore {t}',
      'less': 'Moins',
      'more': 'Plus',
      'pauseFades': 'Fondu pause/reprise',
      'pauseFadesDescription': 'Le son baisse et remonte en douceur.',
      'export': 'Exporter',
      'exportM3u': 'Playlist M3U',
      'exportM3uDescription': "Pour d'autres lecteurs.",
      'exportCsv': 'Tableau CSV',
      'exportCsvDescription': 'Pour un tableur.',
      'exportShare': 'Partager',
      'exportSave': 'Enregistrer dans un dossier',
      'exportSaved': 'Playlist exportée',
      'exportFailed': 'Export impossible',
      'exportEmpty': 'Cette playlist est vide',
      'recent': 'Historique',
      'recentTitle': 'Récemment écoutés',
      'recentEmpty': 'Rien pour le moment',
    },
  };
}
