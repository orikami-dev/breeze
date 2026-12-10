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
import 'package:musify/ongaku/brand.dart';

/// Strings of the brand zone: About credits and the Settings layout (its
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

  /// "Ondéa par ORIKAMI (Orikami), basé sur Musify de Valeri Gokadze".
  String get credit => _t('credit');

  /// "Anciennement Ongaku".
  String get formerly => _t('formerly');

  String upstreamVersion(String version) =>
      _t('upstreamVersion').replaceAll('{version}', version);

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
      'credit':
          '$appName by $studioName ($ongakuAuthor), based on '
          '$upstreamName by $upstreamAuthor',
      'formerly': 'Formerly $formerAppName',
      'upstreamVersion': '$upstreamName {version}',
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
      'credit':
          '$appName par $studioName ($ongakuAuthor), basé sur '
          '$upstreamName de $upstreamAuthor',
      'formerly': 'Anciennement $formerAppName',
      'upstreamVersion': '$upstreamName {version}',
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
