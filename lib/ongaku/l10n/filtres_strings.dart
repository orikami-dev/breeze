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

/// Breeze 2.3 strings of « Ne plus proposer », the explicit filter and
/// « Radio hors ligne ». Kept out of upstream's ARB files; falls back to
/// English for languages not listed here.
class FiltresStrings {
  const FiltresStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static FiltresStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static FiltresStrings forLanguage(String code) => _all.containsKey(code)
      ? FiltresStrings._(code, _all[code]!)
      : FiltresStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Song menus.
  String get hideSong => _t('hideSong');
  String get hideArtist => _t('hideArtist');
  String get songHidden => _t('songHidden');
  String artistHidden(String artist) =>
      _t('artistHidden').replaceAll('{artist}', artist);
  String get undo => _t('undo');

  // « Titres et artistes masqués ».
  String get hiddenTitle => _t('hiddenTitle');
  String get hiddenEntry => _t('hiddenEntry');
  String get hiddenInfo => _t('hiddenInfo');
  String get songs => _t('songs');
  String get artists => _t('artists');
  String get nothingHidden => _t('nothingHidden');
  String get show => _t('show');
  String get shownAgain => _t('shownAgain');

  // Explicit.
  String get explicitTitle => _t('explicitTitle');
  String get explicitDesc => _t('explicitDesc');
  String get explicitLocked => _t('explicitLocked');
  String get explicit => _t('explicit');

  // Radio hors ligne.
  String get offlineRadio => _t('offlineRadio');
  String get offlineRadioDesc => _t('offlineRadioDesc');
  String get offlineRadioHome => _t('offlineRadioHome');
  String get offlineRadioFrom => _t('offlineRadioFrom');
  String get offlineRadioEmpty => _t('offlineRadioEmpty');
  String get play => _t('play');

  static const _all = <String, Map<String, String>>{
    'en': {
      'hideSong': "Don't suggest this song",
      'hideArtist': "Don't suggest this artist",
      'songHidden': "This song won't be suggested",
      'artistHidden': "{artist} won't be suggested",
      'undo': 'Undo',
      'hiddenTitle': 'Hidden songs and artists',
      'hiddenEntry': 'Never suggested by the app',
      'hiddenInfo': 'They stay in search, albums and your playlists.',
      'songs': 'Songs',
      'artists': 'Artists',
      'nothingHidden': 'Nothing hidden.',
      'show': 'Show',
      'shownAgain': 'Suggested again',
      'explicitTitle': 'Hide explicit songs',
      'explicitDesc': 'Only songs YouTube Music marks as explicit.',
      'explicitLocked': 'Explicit songs are hidden',
      'explicit': 'Explicit',
      'offlineRadio': 'Offline radio',
      'offlineRadioDesc': 'Endless, from your downloads',
      'offlineRadioHome': 'No network? Your downloads, endlessly.',
      'offlineRadioFrom': 'Offline radio from this song',
      'offlineRadioEmpty': 'Download songs to start the radio.',
      'play': 'Play',
    },
    'fr': {
      'hideSong': 'Ne plus proposer ce titre',
      'hideArtist': 'Ne plus proposer cet artiste',
      'songHidden': 'Ce titre ne sera plus proposé',
      'artistHidden': '{artist} ne sera plus proposé',
      'undo': 'Annuler',
      'hiddenTitle': 'Titres et artistes masqués',
      'hiddenEntry': 'Jamais proposés par l’app',
      'hiddenInfo':
          'Ils restent dans la recherche, les albums et vos playlists.',
      'songs': 'Titres',
      'artists': 'Artistes',
      'nothingHidden': 'Rien de masqué.',
      'show': 'Afficher',
      'shownAgain': 'De nouveau proposé',
      'explicitTitle': 'Masquer les titres explicites',
      'explicitDesc': 'Seulement ceux que YouTube Music signale.',
      'explicitLocked': 'Les titres explicites sont masqués',
      'explicit': 'Explicite',
      'offlineRadio': 'Radio hors ligne',
      'offlineRadioDesc': 'Sans fin, avec vos téléchargements',
      'offlineRadioHome': 'Pas de réseau ? Vos téléchargements, sans fin.',
      'offlineRadioFrom': 'Radio hors ligne à partir de ce titre',
      'offlineRadioEmpty': 'Téléchargez des titres pour lancer la radio.',
      'play': 'Lancer',
    },
  };
}
