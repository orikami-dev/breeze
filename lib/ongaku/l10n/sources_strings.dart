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

/// Strings of the world radio and unified search screens. Same model as
/// `ongaku_strings.dart`: kept out of upstream's ARB files, English fallback.
class SourcesStrings {
  const SourcesStrings._(this._values);

  final Map<String, String> _values;

  static SourcesStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static SourcesStrings forLanguage(String code) =>
      SourcesStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // Radio.
  String get radio => _t('radio');
  String get radioSearchHint => _t('radioSearchHint');
  String get favorites => _t('favorites');
  String get recentlyPlayed => _t('recentlyPlayed');
  String popularIn(String country) =>
      _t('popularIn').replaceAll('{country}', country);
  String get popularNearYou => _t('popularNearYou');
  String get topWorld => _t('topWorld');
  String get genres => _t('genres');
  String get seeAll => _t('seeAll');
  String get country => _t('country');
  String get chooseCountry => _t('chooseCountry');
  String get searchCountry => _t('searchCountry');
  String get phoneCountry => _t('phoneCountry');
  String get directoryUnreachable => _t('directoryUnreachable');
  String get builtInStations => _t('builtInStations');
  String get noStations => _t('noStations');
  String get retry => _t('retry');
  String get listen => _t('listen');
  String get addFavorite => _t('addFavorite');
  String get removeFavorite => _t('removeFavorite');
  String get stationInfo => _t('stationInfo');
  String get bitrate => _t('bitrate');
  String kbps(int n) => _t('kbps').replaceAll('{n}', '$n');
  String get format => _t('format');
  String get language => _t('language');
  String get tags => _t('tags');
  String get popularity => _t('popularity');
  String plays(int n) => _t('plays').replaceAll('{n}', '$n');
  String get playFailed => _t('playFailed');
  String get directoryCredit => _t('directoryCredit');
  String get liveRadio => _t('liveRadio');
  String get radioStation => _t('radioStation');
  String get plainHttpNote => _t('plainHttpNote');
  String stationCount(int n) =>
      _t(n == 1 ? 'stationOne' : 'stationMany').replaceAll('{n}', '$n');
  String get unknown => _t('unknown');
  String get stationsLoading => _t('stationsLoading');

  /// Label of a genre chip, by its directory tag.
  String genre(String tag) => _values['g_$tag'] ?? _all['en']!['g_$tag'] ?? tag;

  // Search.
  String get searchHint => _t('searchHint');
  String get filterAll => _t('filterAll');
  String get filterSongs => _t('filterSongs');
  String get filterArtists => _t('filterArtists');
  String get filterAlbums => _t('filterAlbums');
  String get filterPlaylists => _t('filterPlaylists');
  String get filterRadios => _t('filterRadios');
  String get filterPhone => _t('filterPhone');
  String get topResult => _t('topResult');
  String get kindSong => _t('kindSong');
  String get kindArtist => _t('kindArtist');
  String get kindAlbum => _t('kindAlbum');
  String get kindPlaylist => _t('kindPlaylist');
  String get kindRadio => _t('kindRadio');
  String get kindLocal => _t('kindLocal');
  String get browse => _t('browse');
  String noResults(String query) =>
      _t('noResults').replaceAll('{query}', query);
  String get noResultsHint => _t('noResultsHint');
  String get voiceSearch => _t('voiceSearch');
  String get voicePrompt => _t('voicePrompt');
  String get voiceFailed => _t('voiceFailed');
  String get offlineSearch => _t('offlineSearch');
  String get play => _t('play');
  String get suggestions => _t('suggestions');

  static const _all = <String, Map<String, String>>{
    'en': {
      'radio': 'Radio',
      'radioSearchHint': 'Search stations',
      'favorites': 'Favourites',
      'recentlyPlayed': 'Recently Played',
      'popularIn': 'Popular in {country}',
      'popularNearYou': 'Popular Near You',
      'topWorld': 'Most Played Worldwide',
      'genres': 'Genres',
      'seeAll': 'See All',
      'country': 'Country',
      'chooseCountry': 'Choose a Country',
      'searchCountry': 'Search for a country',
      'phoneCountry': 'This phone’s country',
      'directoryUnreachable': 'The radio directory can’t be reached. Here are the built-in stations.',
      'builtInStations': 'Built-in Stations',
      'noStations': 'No stations found',
      'retry': 'Try Again',
      'listen': 'Listen',
      'addFavorite': 'Add to Favourites',
      'removeFavorite': 'Remove from Favourites',
      'stationInfo': 'Station Info',
      'bitrate': 'Bitrate',
      'kbps': '{n} kbps',
      'format': 'Format',
      'language': 'Language',
      'tags': 'Genres',
      'popularity': 'Popularity',
      'plays': '{n} plays today',
      'playFailed': 'This station can’t be played right now.',
      'directoryCredit': 'Stations from radio-browser.info, a free directory kept by its community.',
      'liveRadio': 'Live Radio',
      'radioStation': 'Radio station',
      'plainHttpNote':
          'This station only broadcasts without encryption (HTTP).',
      'stationOne': '{n} station',
      'stationMany': '{n} stations',
      'unknown': 'Unknown',
      'stationsLoading': 'Loading stations…',
      'g_pop': 'Pop',
      'g_rock': 'Rock',
      'g_jazz': 'Jazz',
      'g_classical': 'Classical',
      'g_electronic': 'Electronic',
      'g_hip hop': 'Hip-Hop',
      'g_news': 'News',
      'g_talk': 'Talk',
      'g_chillout': 'Chill',
      'g_dance': 'Dance',
      'g_ambient': 'Ambient',
      'g_lounge': 'Lounge',
      'g_metal': 'Metal',
      'g_reggae': 'Reggae',
      'g_blues': 'Blues',
      'g_country': 'Country',
      'g_soul': 'Soul',
      'g_funk': 'Funk',
      'g_latin': 'Latin',
      'g_world': 'World',
      'g_oldies': 'Oldies',
      'g_80s': '80s',
      'g_90s': '90s',
      'g_indie': 'Indie',
      'g_sports': 'Sports',
      'searchHint': 'Songs, artists, radio, files…',
      'filterAll': 'All',
      'filterSongs': 'Songs',
      'filterArtists': 'Artists',
      'filterAlbums': 'Albums',
      'filterPlaylists': 'Playlists',
      'filterRadios': 'Radio',
      'filterPhone': 'On This Phone',
      'topResult': 'Top Result',
      'kindSong': 'Song',
      'kindArtist': 'Artist',
      'kindAlbum': 'Album',
      'kindPlaylist': 'Playlist',
      'kindRadio': 'Radio station',
      'kindLocal': 'On this phone',
      'browse': 'Browse',
      'noResults': 'No results for “{query}”',
      'noResultsHint': 'Check the spelling or try another filter.',
      'voiceSearch': 'Voice search',
      'voicePrompt': 'Say a song, an artist or a station',
      'voiceFailed': 'Voice search isn’t available right now.',
      'offlineSearch': 'Offline: searching the files on this phone and the built-in stations.',
      'play': 'Play',
      'suggestions': 'Suggestions',
    },
    'fr': {
      'radio': 'Radio',
      'radioSearchHint': 'Rechercher une station',
      'favorites': 'Favoris',
      'recentlyPlayed': 'Écoutées récemment',
      'popularIn': 'Populaires : {country}',
      'popularNearYou': 'Populaires près de chez vous',
      'topWorld': 'Les plus écoutées dans le monde',
      'genres': 'Genres',
      'seeAll': 'Tout voir',
      'country': 'Pays',
      'chooseCountry': 'Choisir un pays',
      'searchCountry': 'Rechercher un pays',
      'phoneCountry': 'Pays du téléphone',
      'directoryUnreachable': 'L’annuaire des radios est injoignable. Voici les stations intégrées.',
      'builtInStations': 'Stations intégrées',
      'noStations': 'Aucune station trouvée',
      'retry': 'Réessayer',
      'listen': 'Écouter',
      'addFavorite': 'Ajouter aux favoris',
      'removeFavorite': 'Retirer des favoris',
      'stationInfo': 'Fiche de la station',
      'bitrate': 'Débit',
      'kbps': '{n} kbit/s',
      'format': 'Format',
      'language': 'Langue',
      'tags': 'Genres',
      'popularity': 'Popularité',
      'plays': '{n} écoutes aujourd’hui',
      'playFailed': 'Impossible de lire cette station pour le moment.',
      'directoryCredit': 'Stations issues de radio-browser.info, un annuaire libre tenu par sa communauté.',
      'liveRadio': 'Radio en direct',
      'radioStation': 'Station de radio',
      'plainHttpNote':
          'Cette station diffuse seulement sans chiffrement (HTTP).',
      'stationOne': '{n} station',
      'stationMany': '{n} stations',
      'unknown': 'Inconnu',
      'stationsLoading': 'Chargement des stations…',
      'g_pop': 'Pop',
      'g_rock': 'Rock',
      'g_jazz': 'Jazz',
      'g_classical': 'Classique',
      'g_electronic': 'Électro',
      'g_hip hop': 'Hip-hop',
      'g_news': 'Infos',
      'g_talk': 'Radio parlée',
      'g_chillout': 'Chill',
      'g_dance': 'Dance',
      'g_ambient': 'Ambient',
      'g_lounge': 'Lounge',
      'g_metal': 'Métal',
      'g_reggae': 'Reggae',
      'g_blues': 'Blues',
      'g_country': 'Country',
      'g_soul': 'Soul',
      'g_funk': 'Funk',
      'g_latin': 'Latino',
      'g_world': 'Musiques du monde',
      'g_oldies': 'Rétro',
      'g_80s': 'Années 80',
      'g_90s': 'Années 90',
      'g_indie': 'Indé',
      'g_sports': 'Sport',
      'searchHint': 'Titres, artistes, radios, fichiers…',
      'filterAll': 'Tout',
      'filterSongs': 'Titres',
      'filterArtists': 'Artistes',
      'filterAlbums': 'Albums',
      'filterPlaylists': 'Playlists',
      'filterRadios': 'Radios',
      'filterPhone': 'Sur le téléphone',
      'topResult': 'Meilleur résultat',
      'kindSong': 'Titre',
      'kindArtist': 'Artiste',
      'kindAlbum': 'Album',
      'kindPlaylist': 'Playlist',
      'kindRadio': 'Station de radio',
      'kindLocal': 'Sur le téléphone',
      'browse': 'Parcourir',
      'noResults': 'Aucun résultat pour « {query} »',
      'noResultsHint': 'Vérifiez l’orthographe ou essayez un autre filtre.',
      'voiceSearch': 'Recherche vocale',
      'voicePrompt': 'Dites un titre, un artiste ou une radio',
      'voiceFailed': 'La recherche vocale n’est pas disponible pour le moment.',
      'offlineSearch': 'Hors ligne : recherche dans les fichiers du téléphone et les stations intégrées.',
      'play': 'Lecture',
      'suggestions': 'Suggestions',
    },
  };
}
