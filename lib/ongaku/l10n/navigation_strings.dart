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

/// Strings of the app structure: tabs, Home and Explore. Kept out of the
/// upstream ARB files like `OngakuStrings`; falls back to English.
class NavigationStrings {
  const NavigationStrings._(this._values);

  final Map<String, String> _values;

  static NavigationStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static NavigationStrings forLanguage(String code) =>
      NavigationStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key] ?? key;

  // Tabs and structure.
  String get home => _t('home');
  String get explore => _t('explore');
  String get library => _t('library');
  String get search => _t('search');
  String get settings => _t('settings');
  String get back => _t('back');

  // Home.
  String get greetingMorning => _t('greetingMorning');
  String get greetingAfternoon => _t('greetingAfternoon');
  String get greetingEvening => _t('greetingEvening');
  String get resume => _t('resume');
  String get likedSongs => _t('likedSongs');
  String get localFiles => _t('localFiles');
  String get downloaded => _t('downloaded');
  String get mixesForYou => _t('mixesForYou');
  String dailyMix(int n) => _t('dailyMix').replaceAll('{n}', '$n');
  String mixArtists(String artists) =>
      _t('mixArtists').replaceAll('{artists}', artists);
  String get shuffleMix => _t('shuffleMix');
  String get shuffleMixSubtitle => _t('shuffleMixSubtitle');
  String get nothingToMix => _t('nothingToMix');
  String get newFromArtists => _t('newFromArtists');
  String becauseYouListened(String title) =>
      _t('becauseYouListened').replaceAll('{title}', title);
  String get recentlyPlayed => _t('recentlyPlayed');
  String get stats => _t('stats');
  String get refresh => _t('refresh');
  String get refreshed => _t('refreshed');
  String get offlineTitle => _t('offlineTitle');
  String get offlineBody => _t('offlineBody');
  String get cachedNotice => _t('cachedNotice');
  String get loadFailed => _t('loadFailed');
  String get retry => _t('retry');
  String get welcomeTitle => _t('welcomeTitle');
  String get welcomeBody => _t('welcomeBody');
  String get play => _t('play');
  String get shuffle => _t('shuffle');
  String songCount(int n) =>
      _t(n == 1 ? 'songCountOne' : 'songCountMany').replaceAll('{n}', '$n');
  String get song => _t('song');
  String get playlist => _t('playlist');
  String get playlists => _t('playlists');
  String get album => _t('album');
  String get artist => _t('artist');
  String get mix => _t('mix');

  // Moods (home chips).
  String mood(String key) => _t('mood_$key');
  String get moodMixStarting => _t('moodMixStarting');

  // Explore.
  String get charts => _t('charts');
  String get topWorld => _t('topWorld');
  String topCountry(String country) =>
      _t('topCountry').replaceAll('{country}', country);
  String get otherCountries => _t('otherCountries');
  String get chooseCountry => _t('chooseCountry');
  String get newReleases => _t('newReleases');
  String get seeAll => _t('seeAll');
  String get genresAndMoods => _t('genresAndMoods');
  String get moodsGroup => _t('moodsGroup');
  String get genresGroup => _t('genresGroup');
  String get curated => _t('curated');
  String get exploreOffline => _t('exploreOffline');
  String get nothingHere => _t('nothingHere');
  String get playAll => _t('playAll');
  String genre(String key) => _t('genre_$key');
  String country(String code) => _t('country_$code');

  static const _all = <String, Map<String, String>>{
    'en': {
      'home': 'Home',
      'explore': 'Explore',
      'library': 'Library',
      'search': 'Search',
      'settings': 'Settings',
      'back': 'Back',
      'greetingMorning': 'Good morning',
      'greetingAfternoon': 'Good afternoon',
      'greetingEvening': 'Good evening',
      'resume': 'Jump back in',
      'likedSongs': 'Favourite songs',
      'localFiles': 'Local files',
      'downloaded': 'Downloaded',
      'mixesForYou': 'Mixes for you',
      'dailyMix': 'Daily Mix {n}',
      'mixArtists': '{artists} and more',
      'shuffleMix': 'Shuffle mix',
      'shuffleMixSubtitle': 'Favourites and local files',
      'nothingToMix': 'Like songs or add local files to make a mix.',
      'newFromArtists': 'New from your artists',
      'becauseYouListened': 'Because you listened to {title}',
      'recentlyPlayed': 'Recently played',
      'stats': 'Listening statistics',
      'refresh': 'Refresh',
      'refreshed': 'Home refreshed',
      'offlineTitle': 'Offline mode',
      'offlineBody':
          'Your downloads, local files and playlists are ready. Online '
          'shelves come back when offline mode is off.',
      'cachedNotice': 'No connection · showing what was saved',
      'loadFailed': 'Couldn’t load this. Check your connection.',
      'retry': 'Try again',
      'welcomeTitle': 'Your home fills up as you listen',
      'welcomeBody':
          'Play a few songs and your mixes, new releases and favourites '
          'will show up here.',
      'play': 'Play',
      'shuffle': 'Shuffle',
      'songCountOne': '{n} song',
      'songCountMany': '{n} songs',
      'song': 'Song',
      'playlist': 'Playlist',
      'playlists': 'Playlists',
      'album': 'Album',
      'artist': 'Artist',
      'mix': 'Mix',
      'mood_energy': 'Energy',
      'mood_relax': 'Chill',
      'mood_focus': 'Focus',
      'mood_workout': 'Workout',
      'mood_party': 'Party',
      'mood_commute': 'On the road',
      'moodMixStarting': 'Starting the mix…',
      'charts': 'Charts',
      'topWorld': 'Top Global',
      'topCountry': 'Top {country}',
      'otherCountries': 'Other countries',
      'chooseCountry': 'Choose a country',
      'newReleases': 'New releases',
      'seeAll': 'See all',
      'genresAndMoods': 'Genres and moods',
      'moodsGroup': 'Moods and moments',
      'genresGroup': 'Genres',
      'curated': 'Playlists to discover',
      'exploreOffline':
          'Explore needs a connection. Turn offline mode off to browse '
          'charts, genres and new releases.',
      'nothingHere': 'Nothing to show here yet.',
      'playAll': 'Play',
      'genre_pop': 'Pop',
      'genre_hiphop': 'Hip-hop',
      'genre_rapfr': 'French rap',
      'genre_rock': 'Rock',
      'genre_electro': 'Electronic',
      'genre_rnb': 'R&B and soul',
      'genre_jazz': 'Jazz',
      'genre_classical': 'Classical',
      'genre_lofi': 'Lo-fi',
      'genre_latin': 'Latin',
      'genre_kpop': 'K-pop',
      'genre_chanson': 'French pop',
      'genre_afro': 'Afro',
      'genre_metal': 'Metal',
      'genre_reggae': 'Reggae',
      'genre_sleep': 'Sleep',
      'country_ZZ': 'Global',
      'country_FR': 'France',
      'country_BE': 'Belgium',
      'country_CH': 'Switzerland',
      'country_CA': 'Canada',
      'country_US': 'United States',
      'country_GB': 'United Kingdom',
      'country_IE': 'Ireland',
      'country_DE': 'Germany',
      'country_AT': 'Austria',
      'country_ES': 'Spain',
      'country_IT': 'Italy',
      'country_PT': 'Portugal',
      'country_NL': 'Netherlands',
      'country_SE': 'Sweden',
      'country_NO': 'Norway',
      'country_DK': 'Denmark',
      'country_FI': 'Finland',
      'country_PL': 'Poland',
      'country_BR': 'Brazil',
      'country_MX': 'Mexico',
      'country_AR': 'Argentina',
      'country_CO': 'Colombia',
      'country_JP': 'Japan',
      'country_KR': 'South Korea',
      'country_IN': 'India',
      'country_ID': 'Indonesia',
      'country_AU': 'Australia',
      'country_ZA': 'South Africa',
      'country_NG': 'Nigeria',
      'country_EG': 'Egypt',
      'country_TR': 'Türkiye',
    },
    'fr': {
      'home': 'Accueil',
      'explore': 'Explorer',
      'library': 'Bibliothèque',
      'search': 'Recherche',
      'settings': 'Réglages',
      'back': 'Retour',
      'greetingMorning': 'Bonjour',
      'greetingAfternoon': 'Bon après-midi',
      'greetingEvening': 'Bonsoir',
      'resume': 'Reprendre',
      'likedSongs': 'Morceaux préférés',
      'localFiles': 'Fichiers locaux',
      'downloaded': 'Téléchargés',
      'mixesForYou': 'Mixes pour vous',
      'dailyMix': 'Mix du jour {n}',
      'mixArtists': '{artists} et plus',
      'shuffleMix': 'Mix aléatoire',
      'shuffleMixSubtitle': 'Favoris et fichiers locaux',
      'nothingToMix':
          'Ajoutez des morceaux préférés ou des fichiers locaux pour créer '
          'un mix.',
      'newFromArtists': 'Nouveautés de vos artistes',
      'becauseYouListened': 'Parce que vous avez écouté {title}',
      'recentlyPlayed': 'Écouté récemment',
      'stats': "Statistiques d'écoute",
      'refresh': 'Actualiser',
      'refreshed': 'Accueil actualisé',
      'offlineTitle': 'Mode hors ligne',
      'offlineBody':
          'Vos téléchargements, fichiers locaux et playlists sont prêts. '
          'Les étagères en ligne reviennent quand le mode hors ligne est '
          'désactivé.',
      'cachedNotice': 'Pas de connexion · dernier contenu enregistré',
      'loadFailed': 'Chargement impossible. Vérifiez votre connexion.',
      'retry': 'Réessayer',
      'welcomeTitle': 'Votre accueil se remplit au fil des écoutes',
      'welcomeBody':
          'Écoutez quelques morceaux : vos mixes, les nouveautés et vos '
          'favoris apparaîtront ici.',
      'play': 'Lecture',
      'shuffle': 'Aléatoire',
      'songCountOne': '{n} morceau',
      'songCountMany': '{n} morceaux',
      'song': 'Morceau',
      'playlist': 'Playlist',
      'playlists': 'Playlists',
      'album': 'Album',
      'artist': 'Artiste',
      'mix': 'Mix',
      'mood_energy': 'Énergie',
      'mood_relax': 'Détente',
      'mood_focus': 'Concentration',
      'mood_workout': 'Sport',
      'mood_party': 'Soirée',
      'mood_commute': 'Route',
      'moodMixStarting': 'Lancement du mix…',
      'charts': 'Classements',
      'topWorld': 'Top Monde',
      'topCountry': 'Top {country}',
      'otherCountries': 'Autres pays',
      'chooseCountry': 'Choisir un pays',
      'newReleases': 'Nouveautés',
      'seeAll': 'Tout voir',
      'genresAndMoods': 'Genres et humeurs',
      'moodsGroup': 'Humeurs et moments',
      'genresGroup': 'Genres',
      'curated': 'Playlists à découvrir',
      'exploreOffline':
          "Explorer a besoin d'une connexion. Désactivez le mode hors ligne "
          'pour parcourir les classements, les genres et les nouveautés.',
      'nothingHere': "Rien à afficher pour l'instant.",
      'playAll': 'Lecture',
      'genre_pop': 'Pop',
      'genre_hiphop': 'Hip-hop',
      'genre_rapfr': 'Rap français',
      'genre_rock': 'Rock',
      'genre_electro': 'Électro',
      'genre_rnb': 'R&B et soul',
      'genre_jazz': 'Jazz',
      'genre_classical': 'Classique',
      'genre_lofi': 'Lo-fi',
      'genre_latin': 'Latino',
      'genre_kpop': 'K-pop',
      'genre_chanson': 'Variété française',
      'genre_afro': 'Afro',
      'genre_metal': 'Metal',
      'genre_reggae': 'Reggae',
      'genre_sleep': 'Sommeil',
      'country_ZZ': 'Monde',
      'country_FR': 'France',
      'country_BE': 'Belgique',
      'country_CH': 'Suisse',
      'country_CA': 'Canada',
      'country_US': 'États-Unis',
      'country_GB': 'Royaume-Uni',
      'country_IE': 'Irlande',
      'country_DE': 'Allemagne',
      'country_AT': 'Autriche',
      'country_ES': 'Espagne',
      'country_IT': 'Italie',
      'country_PT': 'Portugal',
      'country_NL': 'Pays-Bas',
      'country_SE': 'Suède',
      'country_NO': 'Norvège',
      'country_DK': 'Danemark',
      'country_FI': 'Finlande',
      'country_PL': 'Pologne',
      'country_BR': 'Brésil',
      'country_MX': 'Mexique',
      'country_AR': 'Argentine',
      'country_CO': 'Colombie',
      'country_JP': 'Japon',
      'country_KR': 'Corée du Sud',
      'country_IN': 'Inde',
      'country_ID': 'Indonésie',
      'country_AU': 'Australie',
      'country_ZA': 'Afrique du Sud',
      'country_NG': 'Nigéria',
      'country_EG': 'Égypte',
      'country_TR': 'Turquie',
    },
  };
}
