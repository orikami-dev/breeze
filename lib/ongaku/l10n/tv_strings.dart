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

/// Breeze 3.0: strings of the TV layout (lib/ongaku/tv/). Kept out of the
/// upstream ARB files; falls back to English.
class TvStrings {
  const TvStrings._(this._values);

  final Map<String, String> _values;

  static TvStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static TvStrings forLanguage(String code) =>
      TvStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key] ?? key;

  /// The rail's entry to the player.
  String get nowPlaying => _t('nowPlaying');

  /// Prompt of the speech recognition screen (remote's search key).
  String get voicePrompt => _t('voicePrompt');

  // Actions (buttons and the list opened by a long press on OK).
  String get play => _t('play');
  String get pause => _t('pause');
  String get open => _t('open');
  String get shuffle => _t('shuffle');
  String get playNext => _t('playNext');
  String get addToQueue => _t('addToQueue');
  String get addFavorite => _t('addFavorite');
  String get removeFavorite => _t('removeFavorite');
  String get goToArtist => _t('goToArtist');
  String get openPlayer => _t('openPlayer');
  String get added => _t('added');

  // Player.
  String get previous => _t('previous');
  String get next => _t('next');
  String get like => _t('like');
  String get lyrics => _t('lyrics');
  String get queue => _t('queue');
  String get upNext => _t('upNext');
  String get noLyrics => _t('noLyrics');
  String get seekHint => _t('seekHint');

  // Search.
  String get speak => _t('speak');
  String get searchHint => _t('searchHint');
  String get songs => _t('songs');
  String get artists => _t('artists');
  String get albums => _t('albums');
  String get playlists => _t('playlists');
  String get recentSearches => _t('recentSearches');
  String get browse => _t('browse');
  String get noResults => _t('noResults');
  String get searchFailed => _t('searchFailed');

  // Pages.
  String get collections => _t('collections');
  String get likedSongs => _t('likedSongs');
  String get pinned => _t('pinned');
  String get recentlyAdded => _t('recentlyAdded');
  String get newRelease => _t('newRelease');
  String get mix => _t('mix');
  String get remoteHint => _t('remoteHint');

  // Breeze 3.1: the pages opened from the TV pages.
  String get playlist => _t('playlist');
  String get album => _t('album');
  String get artist => _t('artist');
  String get follow => _t('follow');
  String get following => _t('following');
  String get download => _t('download');
  String get loading => _t('loading');
  String get noSongs => _t('noSongs');
  String get popular => _t('popular');

  // Breeze 3.3: « Personnaliser l'accueil » and Radios.
  String get moveUp => _t('moveUp');
  String get moveDown => _t('moveDown');
  String get tvCountry => _t('tvCountry');
  String get chosen => _t('chosen');
  String minutes(int n) => _t('minutes').replaceAll('{n}', '$n');
  String hours(int h, int m) =>
      _t('hours').replaceAll('{h}', '$h').replaceAll('{m}', '$m');

  static const _all = <String, Map<String, String>>{
    'en': {
      'nowPlaying': 'Now Playing',
      'voicePrompt': 'Search for music',
      'play': 'Play',
      'pause': 'Pause',
      'open': 'Open',
      'shuffle': 'Shuffle',
      'playNext': 'Play Next',
      'addToQueue': 'Add to Queue',
      'addFavorite': 'Add to Favourites',
      'removeFavorite': 'Remove from Favourites',
      'goToArtist': 'Go to Artist',
      'openPlayer': 'Open Player',
      'added': 'Added',
      'previous': 'Previous',
      'next': 'Next',
      'like': 'Favourite',
      'lyrics': 'Lyrics',
      'queue': 'Queue',
      'upNext': 'Up Next',
      'noLyrics': 'No lyrics',
      'seekHint': '← → 10 s',
      'speak': 'Speak',
      'searchHint': 'Songs, artists, albums',
      'songs': 'Songs',
      'artists': 'Artists',
      'albums': 'Albums',
      'playlists': 'Playlists',
      'recentSearches': 'Recent Searches',
      'browse': 'Browse',
      'noResults': 'No results',
      'searchFailed': 'Search failed. Try again.',
      'collections': 'Collections',
      'likedSongs': 'Favourites',
      'pinned': 'Pinned',
      'recentlyAdded': 'Recently Added',
      'newRelease': 'New Release',
      'mix': 'Mix',
      'remoteHint': 'Hold OK for more',
      'playlist': 'Playlist',
      'album': 'Album',
      'artist': 'Artist',
      'follow': 'Follow',
      'following': 'Following',
      'download': 'Download',
      'loading': 'Loading…',
      'noSongs': 'No songs',
      'popular': 'Popular',
      'minutes': '{n} min',
      'hours': '{h} h {m} min',
      'moveUp': 'Move up',
      'moveDown': 'Move down',
      'tvCountry': "This TV's country",
      'chosen': 'Chosen',
    },
    'fr': {
      'nowPlaying': "À l'écoute",
      'voicePrompt': 'Chercher de la musique',
      'play': 'Lire',
      'pause': 'Pause',
      'open': 'Ouvrir',
      'shuffle': 'Aléatoire',
      'playNext': 'Lire ensuite',
      'addToQueue': 'Ajouter à la file',
      'addFavorite': 'Ajouter aux favoris',
      'removeFavorite': 'Retirer des favoris',
      'goToArtist': "Aller à l'artiste",
      'openPlayer': 'Ouvrir le lecteur',
      'added': 'Ajouté',
      'previous': 'Précédent',
      'next': 'Suivant',
      'like': 'Favori',
      'lyrics': 'Paroles',
      'queue': "File d'attente",
      'upNext': 'À suivre',
      'noLyrics': 'Pas de paroles',
      'seekHint': '← → 10 s',
      'speak': 'Parler',
      'searchHint': 'Titres, artistes, albums',
      'songs': 'Titres',
      'artists': 'Artistes',
      'albums': 'Albums',
      'playlists': 'Playlists',
      'recentSearches': 'Recherches récentes',
      'browse': 'Parcourir',
      'noResults': 'Aucun résultat',
      'searchFailed': 'La recherche a échoué. Réessayez.',
      'collections': 'Collections',
      'likedSongs': 'Favoris',
      'pinned': 'Épinglés',
      'recentlyAdded': 'Ajoutés récemment',
      'newRelease': 'Nouveauté',
      'mix': 'Mix',
      'remoteHint': "Maintenez OK pour plus d'options",
      'playlist': 'Playlist',
      'album': 'Album',
      'artist': 'Artiste',
      'follow': 'Suivre',
      'following': 'Suivi',
      'download': 'Télécharger',
      'loading': 'Chargement…',
      'noSongs': 'Aucun titre',
      'popular': 'Populaires',
      'minutes': '{n} min',
      'hours': '{h} h {m} min',
      'moveUp': 'Monter',
      'moveDown': 'Descendre',
      'tvCountry': 'Pays de la télé',
      'chosen': 'Choisi',
    },
    'de': {
      'nowPlaying': 'Läuft gerade',
      'voicePrompt': 'Musik suchen',
      'play': 'Abspielen',
      'pause': 'Pause',
      'open': 'Öffnen',
      'shuffle': 'Zufällig',
      'playNext': 'Als Nächstes',
      'addToQueue': 'Zur Warteschlange',
      'addFavorite': 'Zu Favoriten',
      'removeFavorite': 'Aus Favoriten entfernen',
      'goToArtist': 'Zum Künstler',
      'openPlayer': 'Player öffnen',
      'added': 'Hinzugefügt',
      'previous': 'Zurück',
      'next': 'Weiter',
      'like': 'Favorit',
      'lyrics': 'Songtext',
      'queue': 'Warteschlange',
      'upNext': 'Als Nächstes',
      'noLyrics': 'Kein Songtext',
      'seekHint': '← → 10 s',
      'speak': 'Sprechen',
      'searchHint': 'Titel, Künstler, Alben',
      'songs': 'Titel',
      'artists': 'Künstler',
      'albums': 'Alben',
      'playlists': 'Playlists',
      'recentSearches': 'Letzte Suchen',
      'browse': 'Entdecken',
      'noResults': 'Keine Ergebnisse',
      'searchFailed': 'Suche fehlgeschlagen.',
      'collections': 'Sammlungen',
      'likedSongs': 'Favoriten',
      'pinned': 'Angeheftet',
      'recentlyAdded': 'Kürzlich hinzugefügt',
      'newRelease': 'Neu',
      'mix': 'Mix',
      'remoteHint': 'OK halten für mehr',
      'moveUp': 'Nach oben',
      'moveDown': 'Nach unten',
      'tvCountry': 'Land des Fernsehers',
      'chosen': 'Gewählt',
    },
    'es': {
      'nowPlaying': 'Sonando',
      'voicePrompt': 'Buscar música',
      'play': 'Reproducir',
      'pause': 'Pausa',
      'open': 'Abrir',
      'shuffle': 'Aleatorio',
      'playNext': 'A continuación',
      'addToQueue': 'Añadir a la cola',
      'addFavorite': 'Añadir a favoritos',
      'removeFavorite': 'Quitar de favoritos',
      'goToArtist': 'Ir al artista',
      'openPlayer': 'Abrir reproductor',
      'added': 'Añadido',
      'previous': 'Anterior',
      'next': 'Siguiente',
      'like': 'Favorito',
      'lyrics': 'Letra',
      'queue': 'Cola',
      'upNext': 'A continuación',
      'noLyrics': 'Sin letra',
      'seekHint': '← → 10 s',
      'speak': 'Hablar',
      'searchHint': 'Canciones, artistas, álbumes',
      'songs': 'Canciones',
      'artists': 'Artistas',
      'albums': 'Álbumes',
      'playlists': 'Listas',
      'recentSearches': 'Búsquedas recientes',
      'browse': 'Explorar',
      'noResults': 'Sin resultados',
      'searchFailed': 'La búsqueda falló.',
      'collections': 'Colecciones',
      'likedSongs': 'Favoritos',
      'pinned': 'Fijados',
      'recentlyAdded': 'Añadidos recientemente',
      'newRelease': 'Novedad',
      'mix': 'Mix',
      'remoteHint': 'Mantén OK para más',
      'moveUp': 'Subir',
      'moveDown': 'Bajar',
      'tvCountry': 'País de la TV',
      'chosen': 'Elegido',
    },
    'it': {
      'nowPlaying': 'In riproduzione',
      'voicePrompt': 'Cerca musica',
      'play': 'Riproduci',
      'pause': 'Pausa',
      'open': 'Apri',
      'shuffle': 'Casuale',
      'playNext': 'Riproduci dopo',
      'addToQueue': 'Aggiungi alla coda',
      'addFavorite': 'Aggiungi ai preferiti',
      'removeFavorite': 'Rimuovi dai preferiti',
      'goToArtist': "Vai all'artista",
      'openPlayer': 'Apri il lettore',
      'added': 'Aggiunto',
      'previous': 'Precedente',
      'next': 'Successivo',
      'like': 'Preferito',
      'lyrics': 'Testo',
      'queue': 'Coda',
      'upNext': 'A seguire',
      'noLyrics': 'Nessun testo',
      'seekHint': '← → 10 s',
      'speak': 'Parla',
      'searchHint': 'Brani, artisti, album',
      'songs': 'Brani',
      'artists': 'Artisti',
      'albums': 'Album',
      'playlists': 'Playlist',
      'recentSearches': 'Ricerche recenti',
      'browse': 'Sfoglia',
      'noResults': 'Nessun risultato',
      'searchFailed': 'Ricerca non riuscita.',
      'collections': 'Raccolte',
      'likedSongs': 'Preferiti',
      'pinned': 'Fissati',
      'recentlyAdded': 'Aggiunti di recente',
      'newRelease': 'Novità',
      'mix': 'Mix',
      'remoteHint': 'Tieni premuto OK per altro',
      'moveUp': 'Sposta su',
      'moveDown': 'Sposta giù',
      'tvCountry': 'Paese della TV',
      'chosen': 'Scelto',
    },
    'pt': {
      'nowPlaying': 'A tocar',
      'voicePrompt': 'Procurar música',
      'play': 'Reproduzir',
      'pause': 'Pausa',
      'open': 'Abrir',
      'shuffle': 'Aleatório',
      'playNext': 'Tocar a seguir',
      'addToQueue': 'Adicionar à fila',
      'addFavorite': 'Adicionar aos favoritos',
      'removeFavorite': 'Remover dos favoritos',
      'goToArtist': 'Ir para o artista',
      'openPlayer': 'Abrir o leitor',
      'added': 'Adicionado',
      'previous': 'Anterior',
      'next': 'Seguinte',
      'like': 'Favorito',
      'lyrics': 'Letra',
      'queue': 'Fila',
      'upNext': 'A seguir',
      'noLyrics': 'Sem letra',
      'seekHint': '← → 10 s',
      'speak': 'Falar',
      'searchHint': 'Músicas, artistas, álbuns',
      'songs': 'Músicas',
      'artists': 'Artistas',
      'albums': 'Álbuns',
      'playlists': 'Playlists',
      'recentSearches': 'Pesquisas recentes',
      'browse': 'Explorar',
      'noResults': 'Sem resultados',
      'searchFailed': 'A pesquisa falhou.',
      'collections': 'Coleções',
      'likedSongs': 'Favoritos',
      'pinned': 'Fixados',
      'recentlyAdded': 'Adicionados recentemente',
      'newRelease': 'Novidade',
      'mix': 'Mix',
      'remoteHint': 'Mantenha OK para mais',
      'moveUp': 'Mover para cima',
      'moveDown': 'Mover para baixo',
      'tvCountry': 'País da TV',
      'chosen': 'Escolhido',
    },
  };
}
