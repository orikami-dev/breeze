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
import 'package:musify/ongaku/brand.dart';

/// Strings of the playlist import (page, progress card, settings row, search,
/// library card). French and English, English for other languages.
class TransfertStrings {
  const TransfertStrings._(this._values);

  final Map<String, String> _values;

  static TransfertStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static TransfertStrings forLanguage(String code) =>
      TransfertStrings._(_all[code] ?? _all['en']!);

  String _t(String key) =>
      (_values[key] ?? _all['en']![key]!).replaceAll('{app}', appName);

  String _n(String key, int n) =>
      _t(n == 1 ? '${key}One' : '${key}Many').replaceAll('{n}', '$n');

  // Assistant.
  String get title => _t('title');
  String get services => _t('services');
  String get privacy => _t('privacy');
  String get onThisPhone => _t('onThisPhone');
  String get howTo => _t('howTo');
  String openFailed(String service) =>
      _t('openFailed').replaceAll('{service}', service);
  String get fromFile => _t('fromFile');
  String get linkField => _t('linkField');
  String get paste => _t('paste');
  String get importAction => _t('importAction');
  String get linkNotRecognized => _t('linkNotRecognized');
  String get nothingCopied => _t('nothingCopied');
  String get imports => _t('imports');
  String get clearFinished => _t('clearFinished');

  // A playlist link pasted in the search field, the « + » of the library.
  String importThis({required bool album}) =>
      _t(album ? 'importAlbum' : 'importPlaylist');
  String get addMenuBody => _t('addMenuBody');

  // One import.
  String get waiting => _t('waiting');
  String get reading => _t('reading');
  String found(int found, int total) =>
      _t(found <= 1 ? 'foundOne' : 'foundMany')
          .replaceAll('{found}', '$found')
          .replaceAll('{total}', '$total');
  String get saving => _t('saving');
  String done(int found, int total) =>
      _t('done')
          .replaceAll('{found}', '$found')
          .replaceAll('{total}', '$total');
  String added(int n) => n == 0 ? _t('upToDate') : _n('added', n);
  String get known => _t('known');
  String get cancelled => _t('cancelled');
  String get update => _t('update');
  String get ignore => _t('ignore');
  String get open => _t('open');
  String get retry => _t('retry');
  String get cancel => _t('cancel');
  String copyMissing(int n) => _n('copyMissing', n);
  String get missingCopied => _t('missingCopied');
  String playlistOf(String service) =>
      _t('playlistOf').replaceAll('{service}', service);

  // Errors.
  String get errLink => _t('errLink');
  String get errNotFound => _t('errNotFound');
  String get errPrivate => _t('errPrivate');
  String errUnreadable(String service) =>
      _t('errUnreadable').replaceAll('{service}', service);
  String get errNetwork => _t('errNetwork');
  String get errRateLimited => _t('errRateLimited');
  String get errFile => _t('errFile');

  // Progress card above the app.
  String get cardTitle => _t('cardTitle');
  String running(int n) => _n('running', n);
  String finished(int n) => _n('finished', n);
  String get seeAll => _t('seeAll');
  String get collapse => _t('collapse');
  String get expand => _t('expand');
  String get close => _t('close');
  String get offerTitle => _t('offerTitle');
  String get offerBody => _t('offerBody');
  String get noThanks => _t('noThanks');

  // Settings row.
  String get entryDescription => _t('entryDescription');
  String detected(List<String> services) =>
      _t('detected').replaceAll('{services}', names(services));

  // Library / home card.
  String promoTitle(List<String> services) =>
      _t('promoTitle').replaceAll('{services}', names(services));
  String get promoBody => _t('promoBody');
  String get promoAction => _t('promoAction');
  String get hide => _t('hide');

  /// "Spotify", "Spotify et Deezer", "Spotify, Deezer et Tidal".
  String names(List<String> services) {
    final list = services.take(3).toList();
    if (list.isEmpty) return '';
    if (list.length == 1) return list.first;
    return '${list.sublist(0, list.length - 1).join(', ')}'
        '${_t('and')}${list.last}';
  }

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Import a Playlist',
      'services':
          'One or more links from Spotify, Deezer, Apple Music, YouTube, SoundCloud, TIDAL, Amazon Music or Qobuz.',
      'privacy':
          "{app} can't see your other apps. It only reads links you share or copy.",
      'onThisPhone': 'On This Phone',
      'howTo':
          'Open a playlist, then Share > {app}. Or copy its link and come back: the import starts.',
      'openFailed': 'Could not open {service}.',
      'fromFile': 'Text or CSV file',
      'linkField': 'Playlist link',
      'paste': 'Paste',
      'linkNotRecognized': 'Unsupported playlist or album link.',
      'nothingCopied': 'No playlist link copied.',
      'imports': 'Imports',
      'clearFinished': 'Clear',
      'importAction': 'Import',
      'importPlaylist': 'Import this playlist?',
      'importAlbum': 'Import this album?',
      'addMenuBody': 'A copied link, another app or a file.',
      'waiting': 'Waiting',
      'reading': 'Reading the playlist…',
      'foundOne': '{found} of {total} songs found',
      'foundMany': '{found} of {total} songs found',
      'saving': 'Creating the playlist…',
      'done': 'Done · {found} of {total} songs',
      'upToDate': 'Already up to date',
      'addedOne': '1 new song added',
      'addedMany': '{n} new songs added',
      'known': 'Already in your library',
      'cancelled': 'Cancelled',
      'update': 'Update',
      'ignore': 'Ignore',
      'open': 'Open',
      'retry': 'Try Again',
      'cancel': 'Cancel',
      'copyMissingOne': 'Copy the missing song',
      'copyMissingMany': 'Copy the {n} missing songs',
      'missingCopied': 'Missing songs copied',
      'playlistOf': '{service} Playlist',
      'errLink': 'Not a playlist link.',
      'errNotFound': 'Playlist not found.',
      'errPrivate': 'Private or empty playlist. Make it public.',
      'errUnreadable': '{service} blocks this link. Import a CSV export instead.',
      'errNetwork': 'No connection or service unavailable.',
      'errRateLimited': 'YouTube is busy. Try again in a few minutes.',
      'errFile': 'No song list in this file (text or CSV).',
      'cardTitle': 'Playlist import',
      'runningOne': '1 import in progress',
      'runningMany': '{n} imports in progress',
      'finishedOne': '1 playlist imported',
      'finishedMany': '{n} playlists imported',
      'seeAll': 'See All',
      'collapse': 'Collapse',
      'expand': 'Show imports',
      'close': 'Close',
      'offerTitle': 'Import the whole playlist?',
      'offerBody': 'This song is from a YouTube playlist.',
      'noThanks': 'No Thanks',
      'entryDescription': 'From Spotify, Deezer, YouTube Music…',
      'detected': '{services} on this phone',
      'promoTitle': 'Import your {services} playlists',
      'promoBody': 'Share a playlist to {app}, it does the rest.',
      'promoAction': 'Import',
      'hide': 'Hide',
      'and': ' and ',
    },
    'fr': {
      'title': 'Importer une playlist',
      'services':
          'Un ou plusieurs liens Spotify, Deezer, Apple Music, YouTube, SoundCloud, TIDAL, Amazon Music ou Qobuz.',
      'privacy':
          '{app} ne voit pas vos autres apps. Seuls les liens partagés ou copiés sont lus.',
      'onThisPhone': 'Sur ce téléphone',
      'howTo':
          "Ouvrez une playlist, puis Partager > {app}. Ou copiez son lien et revenez : l'import démarre.",
      'openFailed': "Impossible d'ouvrir {service}.",
      'fromFile': 'Fichier texte ou CSV',
      'linkField': 'Lien de la playlist',
      'paste': 'Coller',
      'linkNotRecognized': "Lien de playlist ou d'album non pris en charge.",
      'nothingCopied': 'Aucun lien de playlist copié.',
      'imports': 'Imports',
      'clearFinished': 'Effacer',
      'importAction': 'Importer',
      'importPlaylist': 'Importer cette playlist ?',
      'importAlbum': 'Importer cet album ?',
      'addMenuBody': 'Un lien copié, une autre app ou un fichier.',
      'waiting': 'En attente',
      'reading': 'Lecture de la playlist…',
      'foundOne': '{found} titre trouvé sur {total}',
      'foundMany': '{found} titres trouvés sur {total}',
      'saving': 'Création de la playlist…',
      'done': 'Terminé · {found} titres sur {total}',
      'upToDate': 'Déjà à jour',
      'addedOne': '1 nouveau titre ajouté',
      'addedMany': '{n} nouveaux titres ajoutés',
      'known': 'Déjà dans votre bibliothèque',
      'cancelled': 'Annulé',
      'update': 'Mettre à jour',
      'ignore': 'Ignorer',
      'open': 'Ouvrir',
      'retry': 'Réessayer',
      'cancel': 'Annuler',
      'copyMissingOne': 'Copier le titre manquant',
      'copyMissingMany': 'Copier les {n} titres manquants',
      'missingCopied': 'Titres manquants copiés',
      'playlistOf': 'Playlist {service}',
      'errLink': "Ce lien n'est pas une playlist.",
      'errNotFound': 'Playlist introuvable.',
      'errPrivate': 'Playlist privée ou vide. Rendez-la publique.',
      'errUnreadable': '{service} bloque ce lien. Importez plutôt un export CSV.',
      'errNetwork': 'Pas de connexion ou service indisponible.',
      'errRateLimited': 'YouTube est saturé. Réessayez dans quelques minutes.',
      'errFile': 'Aucune liste de titres dans ce fichier (texte ou CSV).',
      'cardTitle': 'Import de playlists',
      'runningOne': '1 import en cours',
      'runningMany': '{n} imports en cours',
      'finishedOne': '1 playlist importée',
      'finishedMany': '{n} playlists importées',
      'seeAll': 'Tout voir',
      'collapse': 'Réduire',
      'expand': 'Voir les imports',
      'close': 'Fermer',
      'offerTitle': 'Importer toute la playlist ?',
      'offerBody': "Ce titre vient d'une playlist YouTube.",
      'noThanks': 'Non merci',
      'entryDescription': 'Depuis Spotify, Deezer, YouTube Music…',
      'detected': '{services} sur ce téléphone',
      'promoTitle': 'Importez vos playlists {services}',
      'promoBody': "Partagez une playlist vers {app}, il s'occupe du reste.",
      'promoAction': 'Importer',
      'hide': 'Masquer',
      'and': ' et ',
    },
  };
}
