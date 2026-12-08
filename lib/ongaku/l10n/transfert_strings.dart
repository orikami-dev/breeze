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

/// Strings of the music transfer (assistant, progress card, settings row,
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
  String get intro => _t('intro');
  String get privacy => _t('privacy');
  String get onThisPhone => _t('onThisPhone');
  String get looking => _t('looking');
  String get noApps => _t('noApps');
  String transferFrom(String service) =>
      _t('transferFrom').replaceAll('{service}', service);
  String get howTo => _t('howTo');
  String get howToMore => _t('howToMore');
  String openFailed(String service) =>
      _t('openFailed').replaceAll('{service}', service);
  String get otherServices => _t('otherServices');
  String get otherServicesHelp => _t('otherServicesHelp');
  String get fromFile => _t('fromFile');
  String get linkField => _t('linkField');
  String get importLink => _t('importLink');
  String get linkNotRecognized => _t('linkNotRecognized');
  String get linkAdded => _t('linkAdded');
  String get imports => _t('imports');
  String get clearFinished => _t('clearFinished');

  // Clipboard.
  String get clipboardTitle => _t('clipboardTitle');
  String clipboardBody(String service) =>
      _t('clipboardBody').replaceAll('{service}', service);
  String get importAction => _t('importAction');
  String get noThanks => _t('noThanks');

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
      'title': 'Transfer Your Music',
      'intro':
          'Share a playlist from your music app to {app}: it finds every song '
          'and adds the playlist to your library.',
      'privacy':
          '{app} never looks inside your other apps (Android does not allow '
          'it). Only the links you share are read.',
      'onThisPhone': 'On This Phone',
      'looking': 'Looking for your music apps…',
      'noApps': 'No music app found on this phone. Paste a link below.',
      'transferFrom': 'Transfer from {service}',
      'howTo': 'Open a playlist, then Share > {app}',
      'howToMore':
          '{app} is not in the list? Tap “More”, or copy the link and come '
          'back: {app} will offer to import it.',
      'openFailed': 'Could not open {service}.',
      'otherServices': 'Other Services',
      'otherServicesHelp': 'Paste the link of a playlist or an album.',
      'fromFile': 'From an exported file (text or CSV)',
      'linkField': 'Playlist link',
      'importLink': 'Import',
      'linkNotRecognized':
          'This link is not a playlist or album {app} can read.',
      'linkAdded': 'Import started',
      'imports': 'Imports',
      'clearFinished': 'Clear',
      'clipboardTitle': 'Import this playlist?',
      'clipboardBody': '{service} link copied',
      'importAction': 'Import',
      'noThanks': 'No Thanks',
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
      'errLink': 'This link does not lead to a playlist.',
      'errNotFound': 'Playlist not found.',
      'errPrivate':
          'Private or empty playlist: make it public, then try again.',
      'errUnreadable':
          '{service} does not show this playlist from its link. Export it '
          'as a CSV file and import the file from Settings > Sources.',
      'errNetwork': 'No connection, or the service is not answering.',
      'errRateLimited': 'YouTube needs a break: try again in a few minutes.',
      'errFile': 'This file could not be read.',
      'cardTitle': 'Music transfer',
      'runningOne': '1 import in progress',
      'runningMany': '{n} imports in progress',
      'finishedOne': '1 playlist imported',
      'finishedMany': '{n} playlists imported',
      'seeAll': 'See All',
      'collapse': 'Collapse',
      'expand': 'Show the imports',
      'close': 'Close',
      'offerTitle': 'Import the whole playlist?',
      'offerBody': 'The shared song is part of a YouTube playlist.',
      'entryDescription': 'From Spotify, Deezer, YouTube Music…',
      'detected': '{services} on this phone',
      'promoTitle': 'You have {services}: transfer your playlists in 2 taps',
      'promoBody': 'Share a playlist to {app}, it does the rest.',
      'promoAction': 'Transfer',
      'hide': 'Hide',
      'and': ' and ',
    },
    'fr': {
      'title': 'Transférer votre musique',
      'intro':
          'Partagez une playlist depuis votre app de musique vers {app} : il '
          'retrouve chaque titre et ajoute la playlist à votre bibliothèque.',
      'privacy':
          '{app} ne regarde jamais dans vos autres apps (Android ne le '
          'permet pas). Seuls les liens que vous partagez sont lus.',
      'onThisPhone': 'Sur ce téléphone',
      'looking': 'Recherche de vos apps de musique…',
      'noApps':
          'Aucune app de musique trouvée sur ce téléphone. Collez un lien '
          'plus bas.',
      'transferFrom': 'Transférer depuis {service}',
      'howTo': 'Ouvrez une playlist, puis Partager > {app}',
      'howToMore':
          '{app} n’est pas dans la liste ? Touchez « Plus », ou copiez le '
          'lien et revenez : {app} proposera de l’importer.',
      'openFailed': 'Impossible d’ouvrir {service}.',
      'otherServices': 'Autres services',
      'otherServicesHelp': 'Collez le lien d’une playlist ou d’un album.',
      'fromFile': 'Depuis un fichier exporté (texte ou CSV)',
      'linkField': 'Lien de la playlist',
      'importLink': 'Importer',
      'linkNotRecognized':
          'Ce lien n’est pas une playlist ou un album que {app} sait lire.',
      'linkAdded': 'Import lancé',
      'imports': 'Imports',
      'clearFinished': 'Effacer',
      'clipboardTitle': 'Importer cette playlist ?',
      'clipboardBody': 'Lien {service} copié',
      'importAction': 'Importer',
      'noThanks': 'Non merci',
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
      'errLink': 'Ce lien ne mène pas à une playlist.',
      'errNotFound': 'Playlist introuvable.',
      'errPrivate':
          'Playlist privée ou vide : rendez-la publique, puis réessayez.',
      'errUnreadable':
          '{service} ne montre pas cette playlist depuis son lien. '
          'Exportez-la en fichier CSV, puis importez le fichier depuis '
          'Réglages > Sources.',
      'errNetwork': 'Pas de connexion, ou le service ne répond pas.',
      'errRateLimited':
          'YouTube demande une pause : réessayez dans quelques minutes.',
      'errFile': 'Ce fichier n’a pas pu être lu.',
      'cardTitle': 'Transfert de musique',
      'runningOne': '1 import en cours',
      'runningMany': '{n} imports en cours',
      'finishedOne': '1 playlist importée',
      'finishedMany': '{n} playlists importées',
      'seeAll': 'Tout voir',
      'collapse': 'Réduire',
      'expand': 'Afficher les imports',
      'close': 'Fermer',
      'offerTitle': 'Importer toute la playlist ?',
      'offerBody': 'Le titre partagé fait partie d’une playlist YouTube.',
      'entryDescription': 'Depuis Spotify, Deezer, YouTube Music…',
      'detected': '{services} sur ce téléphone',
      'promoTitle':
          'Vous avez {services} : transférez vos playlists en 2 touches',
      'promoBody': 'Partagez une playlist vers {app}, il s’occupe du reste.',
      'promoAction': 'Transférer',
      'hide': 'Masquer',
      'and': ' et ',
    },
  };
}
