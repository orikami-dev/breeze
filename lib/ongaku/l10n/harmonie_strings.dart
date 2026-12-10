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

/// Strings of the glass song menu, the selection bar and the swipes
/// (Breeze 2.3 « harmonie »). Kept out of upstream's ARB files; falls back
/// to English for languages not listed here.
class HarmonieStrings {
  const HarmonieStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static HarmonieStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static HarmonieStrings forLanguage(String code) => _all.containsKey(code)
      ? HarmonieStrings._(code, _all[code]!)
      : HarmonieStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // The song menu: short labels on the chips, whole ones for screen
  // readers and for the rows.
  String get moreActions => _t('moreActions');
  String get playNext => _t('playNext');
  String get queue => _t('queue');
  String get addToQueue => _t('addToQueue');
  String get favourite => _t('favourite');
  String get addToFavourites => _t('addToFavourites');
  String get removeFromFavourites => _t('removeFromFavourites');
  String get download => _t('download');
  String get downloaded => _t('downloaded');
  String get removeDownload => _t('removeDownload');
  String get playlist => _t('playlist');
  String get addToPlaylist => _t('addToPlaylist');
  String get mix => _t('mix');
  String get createMix => _t('createMix');
  String get goToArtist => _t('goToArtist');
  String get goToAlbum => _t('goToAlbum');
  String get findingAlbum => _t('findingAlbum');
  String get albumNotFound => _t('albumNotFound');
  String get rename => _t('rename');
  String get removeFromPlaylist => _t('removeFromPlaylist');
  String get removeFromHistory => _t('removeFromHistory');
  String get lessLikeThis => _t('lessLikeThis');
  String get songAdded => _t('songAdded');
  String get addedToFavourites => _t('addedToFavourites');
  String get removedFromFavourites => _t('removedFromFavourites');
  String get downloadDone => _t('downloadDone');
  String get downloadRemoved => _t('downloadRemoved');
  String get error => _t('error');

  // The selection bar.
  String selected(int n) =>
      _t(n == 1 ? 'selectedOne' : 'selectedMany').replaceAll('{n}', '$n');
  String get selectAll => _t('selectAll');
  String get deselectAll => _t('deselectAll');
  String get close => _t('close');
  String get remove => _t('remove');
  String get delete => _t('delete');
  String get removeFromLiked => _t('removeFromLiked');
  String get removeDownloads => _t('removeDownloads');

  // The swipes.
  String get removed => _t('removed');
  String get undo => _t('undo');
  String get swipeRemoveHint => _t('swipeRemoveHint');

  // Dialog buttons, the same everywhere.
  String get cancel => _t('cancel');
  String get ok => _t('ok');

  // Page headers: the button next to « Lecture » (one short word, so the
  // pair stays on one line) and the number of songs.
  String get shuffle => _t('shuffle');
  String songCount(int n) =>
      _t(n == 1 ? 'songOne' : 'songMany').replaceAll('{n}', '$n');

  static const _all = <String, Map<String, String>>{
    'en': {
      'moreActions': 'More',
      'playNext': 'Play next',
      'queue': 'Queue',
      'addToQueue': 'Add to queue',
      'favourite': 'Favourite',
      'addToFavourites': 'Add to favourites',
      'removeFromFavourites': 'Remove from favourites',
      'download': 'Download',
      'downloaded': 'Downloaded',
      'removeDownload': 'Remove download',
      'playlist': 'Playlist',
      'addToPlaylist': 'Add to a playlist',
      'mix': 'Mix',
      'createMix': 'Create mix',
      'goToArtist': 'Go to artist',
      'goToAlbum': 'Go to album',
      'findingAlbum': 'Looking for the album…',
      'albumNotFound': 'Album not found',
      'rename': 'Rename',
      'removeFromPlaylist': 'Remove from playlist',
      'removeFromHistory': 'Remove from history',
      'lessLikeThis': 'Less like this',
      'songAdded': 'Added to queue',
      'addedToFavourites': 'Added to favourites',
      'removedFromFavourites': 'Removed from favourites',
      'downloadDone': 'Downloaded',
      'downloadRemoved': 'Download removed',
      'error': 'Something went wrong',
      'selectedOne': '{n} selected',
      'selectedMany': '{n} selected',
      'selectAll': 'Select all',
      'deselectAll': 'Deselect all',
      'close': 'Close',
      'remove': 'Remove',
      'delete': 'Delete',
      'removeFromLiked': 'Remove from favourites',
      'removeDownloads': 'Remove downloads',
      'removed': 'Removed',
      'undo': 'Undo',
      'swipeRemoveHint': 'Remove',
      'cancel': 'Cancel',
      'ok': 'OK',
      'shuffle': 'Shuffle',
      'songOne': '{n} song',
      'songMany': '{n} songs',
    },
    'fr': {
      'moreActions': 'Plus',
      'playNext': 'Lire ensuite',
      'queue': 'À la file',
      'addToQueue': 'Ajouter à la file',
      'favourite': 'Favori',
      'addToFavourites': 'Ajouter aux favoris',
      'removeFromFavourites': 'Retirer des favoris',
      'download': 'Télécharger',
      'downloaded': 'Téléchargé',
      'removeDownload': 'Supprimer le téléchargement',
      'playlist': 'Playlist',
      'addToPlaylist': 'Ajouter à une playlist',
      'mix': 'Mix',
      'createMix': 'Créer un mix',
      'goToArtist': 'Voir l\'artiste',
      'goToAlbum': 'Voir l\'album',
      'findingAlbum': 'Recherche de l\'album…',
      'albumNotFound': 'Album introuvable',
      'rename': 'Renommer',
      'removeFromPlaylist': 'Retirer de la playlist',
      'removeFromHistory': 'Retirer de l\'historique',
      'lessLikeThis': 'Moins comme ça',
      'songAdded': 'Ajouté à la file',
      'addedToFavourites': 'Ajouté aux favoris',
      'removedFromFavourites': 'Retiré des favoris',
      'downloadDone': 'Téléchargé',
      'downloadRemoved': 'Téléchargement supprimé',
      'error': 'Une erreur est survenue',
      'selectedOne': '{n} sélectionné',
      'selectedMany': '{n} sélectionnés',
      'selectAll': 'Tout sélectionner',
      'deselectAll': 'Tout désélectionner',
      'close': 'Fermer',
      'remove': 'Retirer',
      'delete': 'Supprimer',
      'removeFromLiked': 'Retirer des favoris',
      'removeDownloads': 'Supprimer les téléchargements',
      'removed': 'Retiré',
      'undo': 'Annuler',
      'swipeRemoveHint': 'Retirer',
      'cancel': 'Annuler',
      'ok': 'OK',
      'shuffle': 'Aléatoire',
      'songOne': '{n} titre',
      'songMany': '{n} titres',
    },
  };
}
