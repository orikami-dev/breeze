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

/// Strings of the free music catalogues (Audius, Jamendo): Explore shelf,
/// catalogue pages, search, settings. Kept out of upstream's ARB files;
/// English for languages not listed here.
class CatalogueStrings {
  const CatalogueStrings._(this._values);

  final Map<String, String> _values;

  static CatalogueStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static CatalogueStrings forLanguage(String code) =>
      CatalogueStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get freeMusic => _t('freeMusic');
  String get off => _t('off');
  String get audiusAbout => _t('audiusAbout');
  String get jamendoAbout => _t('jamendoAbout');
  String get trending => _t('trending');
  String get popular => _t('popular');
  String get popularAlbums => _t('popularAlbums');
  String get songs => _t('songs');
  String get artists => _t('artists');
  String get albums => _t('albums');
  String get playlists => _t('playlists');
  String get all => _t('all');
  String get play => _t('play');
  String get shuffle => _t('shuffle');
  String seeOn(String name) => _t('seeOn').replaceAll('{name}', name);
  String get creditAudius => _t('creditAudius');
  String get creditJamendo => _t('creditJamendo');
  String unreachable(String name) =>
      _t('unreachable').replaceAll('{name}', name);
  String get retry => _t('retry');
  String get nothing => _t('nothing');
  String get offline => _t('offline');
  String get kindArtist => _t('kindArtist');
  String get kindAlbum => _t('kindAlbum');
  String get kindPlaylist => _t('kindPlaylist');
  String get license => _t('license');
  String songCount(int n) =>
      _t(n == 1 ? 'songOne' : 'songMany').replaceAll('{n}', '$n');

  // Breeze 2.1 « Chacun entre ses clés »: the Jamendo client id.
  String get clientId => _t('clientId');
  String get jamendoKeyHelp => _t('jamendoKeyHelp');
  String get jamendoKeyLink => _t('jamendoKeyLink');
  String get keyTest => _t('keyTest');
  String get keySave => _t('keySave');
  String get keyEdit => _t('keyEdit');
  String get keyRemove => _t('keyRemove');
  String get keyCancel => _t('keyCancel');
  String get keyValid => _t('keyValid');
  String get keyInvalid => _t('keyInvalid');
  String get keyRefused => _t('keyRefused');
  String get keyBusy => _t('keyBusy');
  String get keyNetwork => _t('keyNetwork');
  String get keyBuild => _t('keyBuild');
  String get keyRemoveQuestion => _t('keyRemoveQuestion');
  String get keyRemoveBody => _t('keyRemoveBody');

  /// Label of an Audius genre chip, by the API's genre name.
  String genre(String name) =>
      _values['g_$name'] ?? _all['en']!['g_$name'] ?? name;

  static const _all = <String, Map<String, String>>{
    'en': {
      'freeMusic': 'Free music',
      'off': 'Off',
      'audiusAbout': 'Independent artists.',
      'jamendoAbout': 'Creative Commons music.',
      'trending': 'Trending',
      'popular': 'Popular',
      'popularAlbums': 'Popular albums',
      'songs': 'Songs',
      'artists': 'Artists',
      'albums': 'Albums',
      'playlists': 'Playlists',
      'all': 'All',
      'play': 'Play',
      'shuffle': 'Shuffle',
      'seeOn': 'See on {name}',
      'creditAudius': 'Music from Audius, by its artists.',
      'creditJamendo': 'Music from Jamendo, under Creative Commons.',
      'unreachable': '{name} is unreachable.',
      'retry': 'Retry',
      'nothing': 'Nothing here.',
      'offline': 'Not available offline.',
      'kindArtist': 'Artist',
      'kindAlbum': 'Album',
      'kindPlaylist': 'Playlist',
      'license': 'Licence',
      'songOne': '1 song',
      'songMany': '{n} songs',
      'clientId': 'Client ID',
      'jamendoKeyHelp': 'Jamendo needs your own free Client ID.',
      'jamendoKeyLink': 'Create a Client ID',
      'keyTest': 'Test',
      'keySave': 'Save',
      'keyEdit': 'Edit',
      'keyRemove': 'Remove',
      'keyCancel': 'Cancel',
      'keyValid': 'Valid Client ID.',
      'keyInvalid': 'This is not a Client ID.',
      'keyRefused': 'Jamendo refused this Client ID.',
      'keyBusy': 'Jamendo is busy. Try again later.',
      'keyNetwork': 'No connection. Try again.',
      'keyBuild': "The app's own.",
      'keyRemoveQuestion': 'Remove the Client ID?',
      'keyRemoveBody': 'Jamendo will be hidden.',
      'g_Electronic': 'Electronic',
      'g_Hip-Hop/Rap': 'Hip-hop',
      'g_Pop': 'Pop',
      'g_Alternative': 'Alternative',
      'g_R&B/Soul': 'R&B',
      'g_Rock': 'Rock',
      'g_Lo-Fi': 'Lo-fi',
      'g_House': 'House',
      'g_Ambient': 'Ambient',
      'g_Jazz': 'Jazz',
      'g_Latin': 'Latin',
      'g_Classical': 'Classical',
    },
    'fr': {
      'freeMusic': 'Musique libre',
      'off': 'Désactivée',
      'audiusAbout': 'Artistes indépendants.',
      'jamendoAbout': 'Musique Creative Commons.',
      'trending': 'Tendances',
      'popular': 'Populaires',
      'popularAlbums': 'Albums populaires',
      'songs': 'Titres',
      'artists': 'Artistes',
      'albums': 'Albums',
      'playlists': 'Playlists',
      'all': 'Tout',
      'play': 'Lecture',
      'shuffle': 'Aléatoire',
      'seeOn': 'Voir sur {name}',
      'creditAudius': 'Musique d’Audius, par ses artistes.',
      'creditJamendo': 'Musique de Jamendo, sous Creative Commons.',
      'unreachable': '{name} est injoignable.',
      'retry': 'Réessayer',
      'nothing': 'Rien ici.',
      'offline': 'Indisponible hors ligne.',
      'kindArtist': 'Artiste',
      'kindAlbum': 'Album',
      'kindPlaylist': 'Playlist',
      'license': 'Licence',
      'songOne': '1 titre',
      'songMany': '{n} titres',
      'clientId': 'Client ID',
      'jamendoKeyHelp': 'Jamendo demande votre propre Client ID, gratuit.',
      'jamendoKeyLink': 'Créer un Client ID',
      'keyTest': 'Tester',
      'keySave': 'Enregistrer',
      'keyEdit': 'Modifier',
      'keyRemove': 'Supprimer',
      'keyCancel': 'Annuler',
      'keyValid': 'Client ID valide.',
      'keyInvalid': "Ce n'est pas un Client ID.",
      'keyRefused': 'Client ID refusé par Jamendo.',
      'keyBusy': 'Jamendo est saturé. Réessayez plus tard.',
      'keyNetwork': 'Pas de connexion. Réessayez.',
      'keyBuild': "Celui de l'app.",
      'keyRemoveQuestion': 'Supprimer le Client ID ?',
      'keyRemoveBody': 'Jamendo sera masqué.',
      'g_Electronic': 'Électro',
      'g_Hip-Hop/Rap': 'Hip-hop',
      'g_Pop': 'Pop',
      'g_Alternative': 'Alternatif',
      'g_R&B/Soul': 'R&B',
      'g_Rock': 'Rock',
      'g_Lo-Fi': 'Lo-fi',
      'g_House': 'House',
      'g_Ambient': 'Ambient',
      'g_Jazz': 'Jazz',
      'g_Latin': 'Latino',
      'g_Classical': 'Classique',
    },
  };
}
