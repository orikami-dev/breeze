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

/// Strings of the grouped Settings (Breeze 2.3): what each category holds
/// and the captions of the small groups inside a category. Kept out of
/// upstream's ARB files; falls back to English.
class ReglagesStrings {
  const ReglagesStrings._(this._values);

  final Map<String, String> _values;

  static ReglagesStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ReglagesStrings forLanguage(String code) =>
      ReglagesStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// One short line under a category row, or null for a category this file
  /// does not know (added later): the row then shows its title only.
  String? summary(String sectionId) {
    final key = 'summary_$sectionId';
    return _all['en']!.containsKey(key) ? _t(key) : null;
  }

  String get groupGestures => _t('groupGestures');
  String get groupRecommendations => _t('groupRecommendations');
  String get groupConnection => _t('groupConnection');
  String get results => _t('results');
  String get groupQuality => _t('groupQuality');

  /// Breeze 3.0.2: the groups of « À propos et aide », one page.
  String get groupUpdates => _t('groupUpdates');
  String get groupHelp => _t('groupHelp');
  String get groupCredits => _t('groupCredits');
  String get lightOrDark => _t('lightOrDark');
  String get updatesAtStart => _t('updatesAtStart');
  String get updatesAtStartDesc => _t('updatesAtStartDesc');
  String get youtubeSuggestions => _t('youtubeSuggestions');
  String get youtubeSuggestionsDesc => _t('youtubeSuggestionsDesc');
  String get hiddenArtistsNone => _t('hiddenArtistsNone');
  String hiddenArtists(int count) =>
      _t(count == 1 ? 'hiddenArtist' : 'hiddenArtists')
          .replaceAll('{count}', '$count');

  // Live values on the category cards of the root.
  String get autoplayOn => _t('autoplayOn');
  String get autoplayOff => _t('autoplayOff');
  String quality(String name) => _t('quality').replaceAll('{name}', name);
  String used(String size) => _t('used').replaceAll('{size}', size);
  String get online => _t('online');
  String get offline => _t('offline');
  String version(String number) => _t('version').replaceAll('{number}', number);

  static const _all = <String, Map<String, String>>{
    'en': {
      'summary_playback': 'Autoplay, gestures, taste',
      'summary_sound': 'Quality, equalizer',
      'summary_storage': 'Space, backup',
      'summary_appearance': 'Theme, dark mode, language',
      'summary_sources': 'Servers, transfer, network',
      'summary_about': 'Updates, logs, licenses',
      'groupGestures': 'Gestures',
      'groupRecommendations': 'Recommendations',
      'groupConnection': 'Connection',
      'results': 'Results',
      'groupQuality': 'Quality',
      'groupUpdates': 'Updates',
      'groupHelp': 'Help',
      'groupCredits': 'Credits',
      'lightOrDark': 'Light or dark',
      'updatesAtStart': 'Check at startup',
      'updatesAtStartDesc': 'Looks for a new version when the app opens.',
      'youtubeSuggestions': 'YouTube suggestions',
      'youtubeSuggestionsDesc':
          'Home suggests songs related to your recent listens.',
      'hiddenArtistsNone': 'Nothing hidden',
      'hiddenArtist': '{count} hidden artist',
      'hiddenArtists': '{count} hidden artists',
      'autoplayOn': 'Autoplay: on',
      'autoplayOff': 'Autoplay: off',
      'quality': 'Quality: {name}',
      'used': '{size} used',
      'online': 'Online',
      'offline': 'Offline',
      'version': 'Version {number}',
    },
    'fr': {
      'summary_playback': 'Lecture auto, gestes, goûts',
      'summary_sound': 'Qualité, égaliseur',
      'summary_storage': 'Espace, sauvegarde',
      'summary_appearance': 'Thème, mode sombre, langue',
      'summary_sources': 'Serveurs, transfert, réseau',
      'summary_about': 'Mises à jour, journaux, licences',
      'groupGestures': 'Gestes',
      'groupRecommendations': 'Recommandations',
      'groupConnection': 'Connexion',
      'results': 'Résultats',
      'groupQuality': 'Qualité',
      'groupUpdates': 'Mises à jour',
      'groupHelp': 'Aide',
      'groupCredits': 'Crédits',
      'lightOrDark': 'Clair ou sombre',
      'updatesAtStart': 'Vérifier au démarrage',
      'updatesAtStartDesc': 'Cherche une nouvelle version à l’ouverture.',
      'youtubeSuggestions': 'Suggestions YouTube',
      'youtubeSuggestionsDesc':
          'L’accueil propose des titres liés à vos dernières écoutes.',
      'hiddenArtistsNone': 'Rien de masqué',
      'hiddenArtist': '{count} artiste masqué',
      'hiddenArtists': '{count} artistes masqués',
      'autoplayOn': 'Lecture auto : oui',
      'autoplayOff': 'Lecture auto : non',
      'quality': 'Qualité : {name}',
      'used': '{size} utilisés',
      'online': 'En ligne',
      'offline': 'Hors ligne',
      'version': 'Version {number}',
    },
  };
}
