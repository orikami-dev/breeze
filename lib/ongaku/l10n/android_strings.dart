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

/// Strings of the Android integrations: Android Auto, media buttons, widget
/// and settings rows. French and English, English for other languages.
class AndroidStrings {
  const AndroidStrings._(this._values);

  final Map<String, String> _values;

  static AndroidStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  /// For places without a [BuildContext], such as the Android Auto browser.
  static AndroidStrings forLanguage(String code) =>
      AndroidStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Android Auto tabs and folders.
  String get home => _t('home');
  String get library => _t('library');
  String get recents => _t('recents');
  String get radios => _t('radios');
  String get playlists => _t('playlists');
  String get artists => _t('artists');
  String get albums => _t('albums');
  String get liked => _t('liked');
  String get allSongs => _t('allSongs');
  String get localFiles => _t('localFiles');
  String get downloaded => _t('downloaded');
  String get upNext => _t('upNext');
  String get forYou => _t('forYou');
  String get yourPlaylists => _t('yourPlaylists');
  String get shuffle => _t('shuffle');
  String get shuffleLibrary => _t('shuffleLibrary');
  String get shuffleLibraryHint => _t('shuffleLibraryHint');
  String get favouriteStations => _t('favouriteStations');
  String get stations => _t('stations');
  String get radioStation => _t('radioStation');
  String get empty => _t('empty');
  String get noRecents => _t('noRecents');
  String get noRadios => _t('noRadios');
  String songCount(int n) =>
      _t(n == 1 ? 'songCountOne' : 'songCountMany').replaceAll('{n}', '$n');

  /// Label of a page of a long list, such as "A – D" or "101 – 200".
  String page(String from, String to) =>
      _t('page').replaceAll('{from}', from).replaceAll('{to}', to);

  // Media buttons (notification, lock screen, car).
  String get like => _t('like');
  String get unlike => _t('unlike');
  String get shuffleOn => _t('shuffleOn');
  String get shuffleOff => _t('shuffleOff');
  String get repeatOff => _t('repeatOff');
  String get repeatAll => _t('repeatAll');
  String get repeatOne => _t('repeatOne');

  // Settings.
  String get carSection => _t('carSection');
  String get resumeOnCar => _t('resumeOnCar');
  String get resumeOnCarHelp => _t('resumeOnCarHelp');

  static const _all = <String, Map<String, String>>{
    'en': {
      'home': 'Home',
      'library': 'Library',
      'recents': 'Recents',
      'radios': 'Radio',
      'playlists': 'Playlists',
      'artists': 'Artists',
      'albums': 'Albums',
      'liked': 'Liked Songs',
      'allSongs': 'All Songs',
      'localFiles': 'Local Files',
      'downloaded': 'Downloaded',
      'upNext': 'Up Next',
      'forYou': 'For You',
      'yourPlaylists': 'Your Playlists',
      'shuffle': 'Shuffle',
      'shuffleLibrary': 'Shuffle Library',
      'shuffleLibraryHint': 'Liked songs, playlists and local files',
      'favouriteStations': 'Favourite Stations',
      'stations': 'Stations',
      'radioStation': 'Radio station',
      'empty': 'Nothing here yet',
      'noRecents': 'Nothing played yet',
      'noRadios': 'No stations',
      'songCountOne': '{n} song',
      'songCountMany': '{n} songs',
      'page': '{from} – {to}',
      'like': 'Like',
      'unlike': 'Remove from Liked',
      'shuffleOn': 'Shuffle on',
      'shuffleOff': 'Shuffle off',
      'repeatOff': 'Repeat off',
      'repeatAll': 'Repeat all',
      'repeatOne': 'Repeat one',
      'carSection': 'Android Auto',
      'resumeOnCar': 'Resume playback when connected',
      'resumeOnCarHelp':
          'When Android Auto connects, the music picks up where it stopped.',
    },
    'fr': {
      'home': 'Accueil',
      'library': 'Bibliothèque',
      'recents': 'Récents',
      'radios': 'Radios',
      'playlists': 'Playlists',
      'artists': 'Artistes',
      'albums': 'Albums',
      'liked': 'Titres aimés',
      'allSongs': 'Tous les titres',
      'localFiles': 'Fichiers locaux',
      'downloaded': 'Téléchargés',
      'upNext': 'À suivre',
      'forYou': 'Pour vous',
      'yourPlaylists': 'Vos playlists',
      'shuffle': 'Lecture aléatoire',
      'shuffleLibrary': 'Bibliothèque en aléatoire',
      'shuffleLibraryHint': 'Titres aimés, playlists et fichiers locaux',
      'favouriteStations': 'Stations favorites',
      'stations': 'Stations',
      'radioStation': 'Station de radio',
      'empty': 'Rien pour le moment',
      'noRecents': 'Aucune écoute récente',
      'noRadios': 'Aucune station',
      'songCountOne': '{n} titre',
      'songCountMany': '{n} titres',
      'page': '{from} – {to}',
      'like': "J'aime",
      'unlike': 'Retirer des titres aimés',
      'shuffleOn': 'Aléatoire activé',
      'shuffleOff': 'Aléatoire désactivé',
      'repeatOff': 'Répétition désactivée',
      'repeatAll': 'Tout répéter',
      'repeatOne': 'Répéter le titre',
      'carSection': 'Android Auto',
      'resumeOnCar': 'Reprendre la lecture au branchement',
      'resumeOnCarHelp': "Quand Android Auto se connecte, la musique reprend là où elle s'était arrêtée.",
    },
  };
}
