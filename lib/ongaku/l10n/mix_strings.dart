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

/// Strings of « Créer un mix » (a mix made from one song) and of saving it
/// as a playlist. Kept out of upstream's ARB files; English for languages
/// not listed here.
class MixStrings {
  const MixStrings._(this._values);

  final Map<String, String> _values;

  static MixStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static MixStrings forLanguage(String code) =>
      MixStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get createMix => _t('createMix');
  String get createMixDescription => _t('createMixDescription');
  String mixTitle(String title) => _t('mixTitle').replaceAll('{title}', title);
  String playlistName(String title) =>
      _t('playlistName').replaceAll('{title}', title);
  String withArtists(String artists) =>
      _t('withArtists').replaceAll('{artists}', artists);
  String get making => _t('making');
  String get nothing => _t('nothing');
  String get retry => _t('retry');
  String get needsConnection => _t('needsConnection');
  String get playNext => _t('playNext');
  String get playLater => _t('playLater');
  String get saveAsPlaylist => _t('saveAsPlaylist');
  String get name => _t('name');
  String get cancel => _t('cancel');
  String get save => _t('save');
  String get saved => _t('saved');
  String get saveFailed => _t('saveFailed');
  String get view => _t('view');
  String get addedNext => _t('addedNext');
  String get addedLater => _t('addedLater');

  static const _all = <String, Map<String, String>>{
    'en': {
      'createMix': 'Create mix',
      'createMixDescription': 'Songs close to this one.',
      'mixTitle': 'Mix: {title}',
      'playlistName': 'Mix {title}',
      'withArtists': 'With {artists}',
      'making': 'Making the mix…',
      'nothing': 'No similar songs found.',
      'retry': 'Try again',
      'needsConnection': 'A connection is needed to make a mix.',
      'playNext': 'Play next',
      'playLater': 'Play later',
      'saveAsPlaylist': 'Save as playlist',
      'name': 'Name',
      'cancel': 'Cancel',
      'save': 'Save',
      'saved': 'Playlist saved',
      'saveFailed': 'The playlist could not be saved.',
      'view': 'View',
      'addedNext': 'The mix plays next',
      'addedLater': 'Mix added to the queue',
    },
    'fr': {
      'createMix': 'Créer un mix',
      'createMixDescription': 'Des titres proches de celui-ci.',
      'mixTitle': 'Mix : {title}',
      'playlistName': 'Mix {title}',
      'withArtists': 'Avec {artists}',
      'making': 'Création du mix…',
      'nothing': 'Aucun titre proche trouvé.',
      'retry': 'Réessayer',
      'needsConnection': 'Connexion requise pour créer un mix.',
      'playNext': 'Lire ensuite',
      'playLater': 'À la suite',
      'saveAsPlaylist': 'Enregistrer en playlist',
      'name': 'Nom',
      'cancel': 'Annuler',
      'save': 'Enregistrer',
      'saved': 'Playlist enregistrée',
      'saveFailed': "La playlist n'a pas pu être enregistrée.",
      'view': 'Voir',
      'addedNext': 'Le mix passe ensuite',
      'addedLater': 'Mix ajouté à la file',
    },
  };
}
