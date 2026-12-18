/*
 *     Ondéa (formerly Ongaku) — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';

/// Strings of the brand zone: the About page and the Settings layout (its
/// six sections and the search field). French and English, English for
/// the other languages.
class MarqueStrings {
  const MarqueStrings._(this._values);

  final Map<String, String> _values;

  static MarqueStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static MarqueStrings forLanguage(String code) =>
      MarqueStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// About page: what Breeze is, in one short line.
  String get aboutTagline => _t('aboutTagline');

  /// About page rows: the notes of this version, then GitHub links.
  String get aboutWhatsNew => _t('aboutWhatsNew');
  String get aboutSourceCode => _t('aboutSourceCode');
  String get aboutAllReleases => _t('aboutAllReleases');
  String get aboutReportIssue => _t('aboutReportIssue');

  String get catPlayback => _t('catPlayback');
  String get catSound => _t('catSound');
  String get catStorage => _t('catStorage');
  String get catAppearance => _t('catAppearance');
  String get catSources => _t('catSources');
  String get catAboutHelp => _t('catAboutHelp');

  String get searchSettings => _t('searchSettings');
  String get searchSettingsShort => _t('searchSettingsShort');
  String get clearSearch => _t('clearSearch');
  String noSettingFound(String query) =>
      _t('noSettingFound').replaceAll('{query}', query);
  String get noSettingFoundHint => _t('noSettingFoundHint');

  static const _all = <String, Map<String, String>>{
    'en': {
      'aboutTagline': 'A light music app. No ads, no account.',
      'aboutWhatsNew': "What's new",
      'aboutSourceCode': 'Source code',
      'aboutAllReleases': 'All versions',
      'aboutReportIssue': 'Report a problem',
      'catPlayback': 'Playback',
      'catSound': 'Sound',
      'catStorage': 'Storage',
      'catAppearance': 'Appearance',
      'catSources': 'Sources',
      'catAboutHelp': 'About and help',
      'searchSettings': 'Search settings',
      'searchSettingsShort': 'Search',
      'clearSearch': 'Clear',
      'noSettingFound': 'No results for “{query}”',
      'noSettingFoundHint': 'Try another word, like theme or cache.',
    },
    'fr': {
      'aboutTagline': 'Une app de musique légère, sans pub ni compte.',
      'aboutWhatsNew': 'Quoi de neuf',
      'aboutSourceCode': 'Code source',
      'aboutAllReleases': 'Toutes les versions',
      'aboutReportIssue': 'Signaler un problème',
      'catPlayback': 'Lecture',
      'catSound': 'Son',
      'catStorage': 'Stockage',
      'catAppearance': 'Apparence',
      'catSources': 'Sources',
      'catAboutHelp': 'À propos et aide',
      'searchSettings': 'Rechercher un paramètre',
      'searchSettingsShort': 'Rechercher',
      'clearSearch': 'Effacer',
      'noSettingFound': 'Aucun paramètre pour « {query} »',
      'noSettingFoundHint': 'Essayez un autre mot, comme thème ou cache.',
    },
  };
}
