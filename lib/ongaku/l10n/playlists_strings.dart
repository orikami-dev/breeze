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
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/smart_rules.dart';

/// Breeze 2.3 strings: smart playlists, playlists from a phrase, folders.
/// Kept out of upstream's ARB files; English for other languages.
class PlaylistsStrings {
  const PlaylistsStrings._(this._lang, this._values);

  final String _lang;
  final Map<String, String> _values;

  static PlaylistsStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static PlaylistsStrings forLanguage(String code) => _all.containsKey(code)
      ? PlaylistsStrings._(code, _all[code]!)
      : PlaylistsStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String _n(String key, int n) {
    final one = _lang == 'fr' ? n < 2 : n == 1;
    return _t('$key${one ? 'One' : 'Many'}').replaceAll('{n}', '$n');
  }

  // Create menu.
  String get emptyPlaylist => _t('emptyPlaylist');
  String get emptyPlaylistBody => _t('emptyPlaylistBody');
  String get smartPlaylist => _t('smartPlaylist');
  String get smartPlaylistBody => _t('smartPlaylistBody');
  String get fromPhrase => _t('fromPhrase');
  String get fromPhraseBody => _t('fromPhraseBody');
  String get newFolderBody => _t('newFolderBody');

  // Smart playlists.
  String get smartBadge => _t('smartBadge');
  String get newSmart => _t('newSmart');
  String get editRules => _t('editRules');
  String get name => _t('name');
  String get defaultName => _t('defaultName');
  String get rules => _t('rules');
  String get matchAll => _t('matchAll');
  String get matchAny => _t('matchAny');
  String get addRule => _t('addRule');
  String get removeRule => _t('removeRule');
  String get noRule => _t('noRule');
  String get limit => _t('limit');
  String get noLimit => _t('noLimit');
  String get order => _t('order');
  String get templates => _t('templates');
  String get save => _t('save');
  String get cancel => _t('cancel');
  String get edit => _t('edit');
  String get delete => _t('delete');
  String get deleteSmart => _t('deleteSmart');
  String get deleteSmartBody => _t('deleteSmartBody');
  String get freeze => _t('freeze');
  String get freezeBody => _t('freezeBody');
  String frozenName(String name) => _t('frozenName').replaceAll('{name}', name);
  String get frozen => _t('frozen');
  String get view => _t('view');
  String get emptySmart => _t('emptySmart');
  String get emptySmartBody => _t('emptySmartBody');
  String get text => _t('text');
  String get yes => _t('yes');
  String get no => _t('no');
  String get download => _t('download');
  String get export => _t('export');
  String songCount(int n) => _n('songCount', n);
  String songsLimit(int n) => _n('songsLimit', n);
  String days(int n) => _n('days', n);
  String times(int n) => _n('times', n);
  String minutes(int n) => _t('minutes').replaceAll('{n}', '$n');

  String field(SmartField field) => _t('field_${field.name}');
  String orderName(SmartOrder order) => _t('order_${order.name}');
  String origin(SongOrigin origin) => _t('origin_${origin.name}');
  String template(SmartTemplate template) => _t('template_${template.name}');

  /// The value of a rule, as its chip shows it.
  String ruleValue(SmartRule rule) {
    if (smartTextFields.contains(rule.field)) {
      return rule.text.trim().isEmpty ? _t('text') : '« ${rule.text.trim()} »';
    }
    return switch (rule.field) {
      SmartField.liked => rule.flag ? _t('yes') : _t('no'),
      SmartField.downloaded => rule.flag ? _t('yes') : _t('no'),
      SmartField.addedWithin || SmartField.notPlayedFor => days(rule.number),
      SmartField.playsAtLeast || SmartField.playsAtMost => times(rule.number),
      SmartField.shorterThan || SmartField.longerThan => minutes(rule.number),
      SmartField.source => origin(rule.origin),
      _ => '',
    };
  }

  // Folders.
  String get moveTo => _t('moveTo');

  // Playlist from a phrase.
  String get phraseTitle => _t('phraseTitle');
  String get phraseHint => _t('phraseHint');
  String get phraseExamples => _t('phraseExamples');
  List<String> get examples => _t('examples').split('|');
  String get make => _t('make');
  String get making => _t('making');
  String get regenerate => _t('regenerate');
  String get play => _t('play');
  String get nothingFound => _t('nothingFound');
  String get needsConnection => _t('needsConnection');
  String get understood => _t('understood');
  String get remove => _t('remove');
  String get saved => _t('saved');
  String get saveFailed => _t('saveFailed');
  String get fromLibrary => _t('fromLibrary');
  String get plainSearch => _t('plainSearch');
  String like(String artist) => _t('like').replaceAll('{artist}', artist);
  String decade(int year) => _t('decade').replaceAll('{year}', '$year');
  String totalMinutes(int n) => _n('totalMinutes', n);

  static const _all = <String, Map<String, String>>{
    'en': {
      'emptyPlaylist': 'Empty Playlist',
      'emptyPlaylistBody': 'Add songs yourself.',
      'smartPlaylist': 'Smart Playlist',
      'smartPlaylistBody': 'Set rules, it updates itself.',
      'fromPhrase': 'From a Phrase',
      'fromPhraseBody': 'Describe the music you want.',
      'newFolderBody': 'Group your playlists.',
      'smartBadge': 'Smart',
      'newSmart': 'New Smart Playlist',
      'editRules': 'Edit Rules',
      'name': 'Name',
      'defaultName': 'Smart Playlist',
      'rules': 'Rules',
      'matchAll': 'All rules',
      'matchAny': 'Any rule',
      'addRule': 'Add Rule',
      'removeRule': 'Remove rule',
      'noRule': 'No rule: every song of your library.',
      'limit': 'Limit',
      'noLimit': 'None',
      'order': 'Order',
      'templates': 'Templates',
      'save': 'Save',
      'cancel': 'Cancel',
      'edit': 'Edit',
      'delete': 'Delete',
      'deleteSmart': 'Delete Smart Playlist',
      'deleteSmartBody': 'The songs stay in your library.',
      'freeze': 'Freeze',
      'freezeBody': 'Save as a regular playlist.',
      'frozenName': '{name} (copy)',
      'frozen': 'Playlist saved',
      'view': 'View',
      'emptySmart': 'No songs yet',
      'emptySmartBody': 'No song of your library matches the rules.',
      'text': 'Text',
      'yes': 'Yes',
      'no': 'No',
      'download': 'Download',
      'export': 'Export',
      'songCountOne': '{n} song',
      'songCountMany': '{n} songs',
      'songsLimitOne': '{n} song',
      'songsLimitMany': '{n} songs',
      'daysOne': '{n} day',
      'daysMany': '{n} days',
      'timesOne': '{n} time',
      'timesMany': '{n} times',
      'minutes': '{n} min',
      'field_liked': 'Favourite',
      'field_artistIs': 'Artist is',
      'field_artistContains': 'Artist contains',
      'field_titleContains': 'Title contains',
      'field_albumContains': 'Album contains',
      'field_addedWithin': 'Added in the last',
      'field_playsAtLeast': 'Played at least',
      'field_playsAtMost': 'Played at most',
      'field_notPlayedFor': 'Not played for',
      'field_neverPlayed': 'Never played',
      'field_downloaded': 'Downloaded',
      'field_source': 'Source',
      'field_shorterThan': 'Shorter than',
      'field_longerThan': 'Longer than',
      'order_recentlyAdded': 'Recently added',
      'order_mostPlayed': 'Most played',
      'order_leastRecentlyPlayed': 'Least recently played',
      'order_random': 'Random',
      'order_title': 'Title',
      'origin_youtube': 'YouTube',
      'origin_phone': 'Phone files',
      'origin_server': 'Server',
      'origin_free': 'Free music',
      'origin_other': 'Other',
      'template_neverPlayed': 'Never Played',
      'template_mostPlayed': 'Most Played',
      'template_recentlyAdded': 'Recently Added',
      'template_forgotten': 'Forgotten',
      'moveTo': 'Move to…',
      'phraseTitle': 'Playlist from a Phrase',
      'phraseHint': 'e.g. 80s rock for running, 1 hour',
      'phraseExamples': 'Examples',
      'examples':
          '80s rock for running, 1 hour|chill japanese music for work|'
          'sad songs like Adele|20 songs from my library to sleep',
      'make': 'Create',
      'making': 'Creating…',
      'regenerate': 'Regenerate',
      'play': 'Play',
      'nothingFound': 'Nothing found. Try other words.',
      'needsConnection': 'A connection is needed.',
      'understood': 'Understood',
      'remove': 'Remove',
      'saved': 'Playlist saved',
      'saveFailed': 'Could not save the playlist.',
      'fromLibrary': 'Your library',
      'plainSearch': 'Search',
      'like': 'Like {artist}',
      'decade': '{year}s',
      'totalMinutesOne': '{n} min',
      'totalMinutesMany': '{n} min',
    },
    'fr': {
      'emptyPlaylist': 'Playlist vide',
      'emptyPlaylistBody': 'Ajoutez vous-même les titres.',
      'smartPlaylist': 'Playlist intelligente',
      'smartPlaylistBody': 'Choisissez des règles, elle se met à jour.',
      'fromPhrase': 'Par phrase',
      'fromPhraseBody': 'Décrivez la musique voulue.',
      'newFolderBody': 'Rangez vos playlists.',
      'smartBadge': 'Intelligente',
      'newSmart': 'Playlist intelligente',
      'editRules': 'Modifier les règles',
      'name': 'Nom',
      'defaultName': 'Playlist intelligente',
      'rules': 'Règles',
      'matchAll': 'Toutes les règles',
      'matchAny': 'Une des règles',
      'addRule': 'Ajouter une règle',
      'removeRule': 'Retirer la règle',
      'noRule': 'Aucune règle : toute votre bibliothèque.',
      'limit': 'Limite',
      'noLimit': 'Aucune',
      'order': 'Ordre',
      'templates': 'Modèles',
      'save': 'Enregistrer',
      'cancel': 'Annuler',
      'edit': 'Modifier',
      'delete': 'Supprimer',
      'deleteSmart': 'Supprimer la playlist',
      'deleteSmartBody': 'Les titres restent dans votre bibliothèque.',
      'freeze': 'Figer',
      'freezeBody': 'Enregistrer une copie fixe.',
      'frozenName': '{name} (copie)',
      'frozen': 'Playlist enregistrée',
      'view': 'Voir',
      'emptySmart': 'Aucun titre pour le moment',
      'emptySmartBody': 'Aucun titre de votre bibliothèque ne correspond.',
      'text': 'Texte',
      'yes': 'Oui',
      'no': 'Non',
      'download': 'Télécharger',
      'export': 'Exporter',
      'songCountOne': '{n} titre',
      'songCountMany': '{n} titres',
      'songsLimitOne': '{n} titre',
      'songsLimitMany': '{n} titres',
      'daysOne': '{n} jour',
      'daysMany': '{n} jours',
      'timesOne': '{n} fois',
      'timesMany': '{n} fois',
      'minutes': '{n} min',
      'field_liked': 'Favori',
      'field_artistIs': 'Artiste est',
      'field_artistContains': 'Artiste contient',
      'field_titleContains': 'Titre contient',
      'field_albumContains': 'Album contient',
      'field_addedWithin': 'Ajouté depuis',
      'field_playsAtLeast': 'Écouté au moins',
      'field_playsAtMost': 'Écouté au plus',
      'field_notPlayedFor': 'Pas écouté depuis',
      'field_neverPlayed': 'Jamais écouté',
      'field_downloaded': 'Téléchargé',
      'field_source': 'Source',
      'field_shorterThan': 'Plus court que',
      'field_longerThan': 'Plus long que',
      'order_recentlyAdded': 'Ajouts récents',
      'order_mostPlayed': 'Les plus écoutés',
      'order_leastRecentlyPlayed': 'Écoutés il y a longtemps',
      'order_random': 'Aléatoire',
      'order_title': 'Titre',
      'origin_youtube': 'YouTube',
      'origin_phone': 'Fichiers du téléphone',
      'origin_server': 'Serveur',
      'origin_free': 'Musique libre',
      'origin_other': 'Autre',
      'template_neverPlayed': 'Jamais écoutés',
      'template_mostPlayed': 'Les plus écoutés',
      'template_recentlyAdded': 'Ajouts récents',
      'template_forgotten': 'Oubliés',
      'moveTo': 'Déplacer vers…',
      'phraseTitle': 'Playlist par phrase',
      'phraseHint': 'Ex. : rock des années 80 pour courir, 1 heure',
      'phraseExamples': 'Exemples',
      'examples':
          'rock des années 80 pour courir, 1 heure|'
          'chill japonais pour travailler|chansons tristes comme Adele|'
          '20 titres de ma bibliothèque pour dormir',
      'make': 'Créer',
      'making': 'Création…',
      'regenerate': 'Régénérer',
      'play': 'Lire',
      'nothingFound': 'Rien trouvé. Essayez d’autres mots.',
      'needsConnection': 'Une connexion est nécessaire.',
      'understood': 'Compris',
      'remove': 'Retirer',
      'saved': 'Playlist enregistrée',
      'saveFailed': 'Impossible d’enregistrer la playlist.',
      'fromLibrary': 'Votre bibliothèque',
      'plainSearch': 'Recherche',
      'like': 'Comme {artist}',
      'decade': 'Années {year}',
      'totalMinutesOne': '{n} min',
      'totalMinutesMany': '{n} min',
    },
  };
}
