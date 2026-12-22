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

/// Strings of « Galaxie » (Breeze 3.2). French and English, English for
/// the other languages.
class GalaxieStrings {
  const GalaxieStrings._(this._values);

  final Map<String, String> _values;

  static GalaxieStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static GalaxieStrings forLanguage(String code) =>
      GalaxieStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String _n(String one, String many, int n) =>
      _t(n == 1 ? one : many).replaceAll('{n}', '$n');

  String get title => _t('title');
  String artists(int n) => _n('artistOne', 'artistMany', n);
  String constellations(int n) =>
      _n('constellationOne', 'constellationMany', n);
  String songs(int n) => _n('songOne', 'songMany', n);

  /// « Constellation de Daft Punk ».
  String constellationOf(String artist) =>
      _t('constellationOf').replaceAll('{artist}', artist);

  String get listen => _t('listen');
  String get listenConstellation => _t('listenConstellation');
  String get surprise => _t('surprise');
  String get playing => _t('playing');
  String get whole => _t('whole');
  String get openArtist => _t('openArtist');
  String get close => _t('close');
  String get hint => _t('hint');
  String get emptyTitle => _t('emptyTitle');
  String get emptyBody => _t('emptyBody');

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Galaxy',
      'artistOne': '{n} artist',
      'artistMany': '{n} artists',
      'constellationOne': '{n} constellation',
      'constellationMany': '{n} constellations',
      'songOne': '{n} song',
      'songMany': '{n} songs',
      'constellationOf': 'Constellation of {artist}',
      'listen': 'Play',
      'listenConstellation': 'Constellation',
      'surprise': 'Surprise me',
      'playing': 'Now playing',
      'whole': 'Whole galaxy',
      'openArtist': 'Open artist',
      'close': 'Close',
      'hint': 'Swipe to turn, touch a star to play',
      'emptyTitle': 'No stars yet',
      'emptyBody': 'Add favourites or a playlist: each artist becomes a star.',
    },
    'fr': {
      'title': 'Galaxie',
      'artistOne': '{n} artiste',
      'artistMany': '{n} artistes',
      'constellationOne': '{n} constellation',
      'constellationMany': '{n} constellations',
      'songOne': '{n} titre',
      'songMany': '{n} titres',
      'constellationOf': 'Constellation de {artist}',
      'listen': 'Écouter',
      'listenConstellation': 'Constellation',
      'surprise': 'Surprise',
      'playing': 'En cours de lecture',
      'whole': 'Toute la galaxie',
      'openArtist': "Voir l'artiste",
      'close': 'Fermer',
      'hint': 'Glissez pour tourner, touchez une étoile pour écouter',
      'emptyTitle': 'Pas encore d\'étoiles',
      'emptyBody': 'Ajoutez des favoris ou une playlist : chaque artiste devient une étoile.',
    },
  };
}
