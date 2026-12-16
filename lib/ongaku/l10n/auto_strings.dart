/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0.1: the words of Android Auto, the same as on the phone
/// (Accueil, Explorer, Bibliothèque, Titres favoris, Mix du jour...).
/// French and English, English for other languages. No `BuildContext`:
/// the car browser runs without one.
class AutoStrings {
  const AutoStrings._(this._values);

  final Map<String, String> _values;

  static AutoStrings forLanguage(String code) =>
      AutoStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Tabs (the phone's dock; search is the car's own button).
  String get home => _t('home');
  String get explore => _t('explore');
  String get library => _t('library');
  String get radios => _t('radios');

  // Accueil.
  String get shuffle => _t('shuffle');
  String get shuffleHint => _t('shuffleHint');
  String get dailyMix => _t('dailyMix');
  String get offlineRadio => _t('offlineRadio');
  String get upNext => _t('upNext');
  String get resume => _t('resume');
  String get forYou => _t('forYou');
  String get sorties => _t('sorties');
  String get recentlyPlayed => _t('recentlyPlayed');
  String get yourPlaylists => _t('yourPlaylists');
  String get newEpisodes => _t('newEpisodes');
  String get favouriteStations => _t('favouriteStations');

  // Explorer.
  String get moods => _t('moods');
  String get genres => _t('genres');

  // Bibliothèque (the phone's rows).
  String get playlists => _t('playlists');
  String get artists => _t('artists');
  String get albums => _t('albums');
  String get songs => _t('songs');
  String get liked => _t('liked');
  String get downloaded => _t('downloaded');
  String get localFiles => _t('localFiles');
  String get podcasts => _t('podcasts');
  String get servers => _t('servers');
  String get freeMusic => _t('freeMusic');

  // Radios.
  String get stations => _t('stations');
  String get radioStation => _t('radioStation');
  String get live => _t('live');

  // Search results, grouped as on the phone.
  String get searchSongs => _t('searchSongs');
  String get searchPlaylists => _t('searchPlaylists');
  String get searchRadios => _t('searchRadios');

  // Messages instead of an empty list or a raw error.
  String get empty => _t('empty');
  String get emptyLiked => _t('emptyLiked');
  String get emptyDownloads => _t('emptyDownloads');
  String get emptyRecents => _t('emptyRecents');
  String get emptyPlaylists => _t('emptyPlaylists');
  String get emptyPlaylist => _t('emptyPlaylist');
  String get emptyLocal => _t('emptyLocal');
  String get emptyPodcasts => _t('emptyPodcasts');
  String get noRadios => _t('noRadios');
  String get needsConnection => _t('needsConnection');
  String get loadFailed => _t('loadFailed');
  String get cannotPlay => _t('cannotPlay');
  String get nothingFound => _t('nothingFound');
  String get nothingOffline => _t('nothingOffline');

  String songCount(int n) =>
      _t(n == 1 ? 'songCountOne' : 'songCountMany').replaceAll('{n}', '$n');

  String episodeCount(int n) =>
      _t(n == 1 ? 'episodeCountOne' : 'episodeCountMany')
          .replaceAll('{n}', '$n');

  /// A page of a long list, such as "A – D" or "101 – 200".
  String page(String from, String to) =>
      _t('page').replaceAll('{from}', from).replaceAll('{to}', to);

  static const _all = <String, Map<String, String>>{
    'en': {
      'home': 'Home',
      'explore': 'Explore',
      'library': 'Library',
      'radios': 'Radio',
      'shuffle': 'Shuffle',
      'shuffleHint': 'Favourites, playlists and files',
      'dailyMix': 'Daily Mix',
      'offlineRadio': 'Offline radio',
      'upNext': 'Up Next',
      'resume': 'Jump back in',
      'forYou': 'For you',
      'sorties': 'New releases',
      'recentlyPlayed': 'Recently played',
      'yourPlaylists': 'Your playlists',
      'newEpisodes': 'New episodes',
      'favouriteStations': 'Favourite stations',
      'moods': 'Moods and moments',
      'genres': 'Genres',
      'playlists': 'Playlists',
      'artists': 'Artists',
      'albums': 'Albums',
      'songs': 'Songs',
      'liked': 'Favourite songs',
      'downloaded': 'Downloaded',
      'localFiles': 'Local files',
      'podcasts': 'Podcasts',
      'servers': 'Servers',
      'freeMusic': 'Free music',
      'stations': 'Stations',
      'radioStation': 'Radio station',
      'live': 'Live',
      'searchSongs': 'Songs',
      'searchPlaylists': 'Playlists',
      'searchRadios': 'Radio',
      'empty': 'Nothing here yet',
      'emptyLiked': 'No favourite songs yet',
      'emptyDownloads': 'Nothing downloaded yet',
      'emptyRecents': 'Nothing played yet',
      'emptyPlaylists': 'No playlists yet',
      'emptyPlaylist': 'This playlist is empty',
      'emptyLocal': 'No local files',
      'emptyPodcasts': 'No podcasts followed',
      'noRadios': 'No stations',
      'needsConnection': 'Needs a connection',
      'loadFailed': "Couldn't load. Try again later.",
      'cannotPlay': "Can't play this now",
      'nothingFound': 'Nothing found',
      'nothingOffline': 'Nothing to play offline',
      'songCountOne': '{n} song',
      'songCountMany': '{n} songs',
      'episodeCountOne': '{n} episode',
      'episodeCountMany': '{n} episodes',
      'page': '{from} – {to}',
    },
    'fr': {
      'home': 'Accueil',
      'explore': 'Explorer',
      'library': 'Bibliothèque',
      'radios': 'Radios',
      'shuffle': 'Lecture aléatoire',
      'shuffleHint': 'Favoris, playlists et fichiers',
      'dailyMix': 'Mix du jour',
      'offlineRadio': 'Radio hors ligne',
      'upNext': 'À suivre',
      'resume': 'Reprendre',
      'forYou': 'Pour vous',
      'sorties': 'Sorties',
      'recentlyPlayed': 'Écoutés récemment',
      'yourPlaylists': 'Vos playlists',
      'newEpisodes': 'Nouveaux épisodes',
      'favouriteStations': 'Stations favorites',
      'moods': 'Humeurs et moments',
      'genres': 'Genres',
      'playlists': 'Playlists',
      'artists': 'Artistes',
      'albums': 'Albums',
      'songs': 'Titres',
      'liked': 'Titres favoris',
      'downloaded': 'Téléchargés',
      'localFiles': 'Fichiers locaux',
      'podcasts': 'Podcasts',
      'servers': 'Serveurs',
      'freeMusic': 'Musique libre',
      'stations': 'Stations',
      'radioStation': 'Station de radio',
      'live': 'En direct',
      'searchSongs': 'Titres',
      'searchPlaylists': 'Playlists',
      'searchRadios': 'Radios',
      'empty': 'Rien pour le moment',
      'emptyLiked': 'Aucun titre favori',
      'emptyDownloads': 'Aucun téléchargement',
      'emptyRecents': 'Aucune écoute récente',
      'emptyPlaylists': 'Aucune playlist',
      'emptyPlaylist': 'Playlist vide',
      'emptyLocal': 'Aucun fichier local',
      'emptyPodcasts': 'Aucun podcast suivi',
      'noRadios': 'Aucune station',
      'needsConnection': 'Connexion requise',
      'loadFailed': 'Chargement impossible. Réessayez plus tard.',
      'cannotPlay': 'Lecture impossible pour le moment',
      'nothingFound': 'Aucun résultat',
      'nothingOffline': 'Rien à écouter hors ligne',
      'songCountOne': '{n} titre',
      'songCountMany': '{n} titres',
      'episodeCountOne': '{n} épisode',
      'episodeCountMany': '{n} épisodes',
      'page': '{from} – {to}',
    },
  };
}
