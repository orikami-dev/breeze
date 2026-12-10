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

/// Breeze 2.4: strings of « Crédits » (lib/ongaku/credits/). Kept out of
/// upstream's ARB files; falls back to English.
class CreditsStrings {
  const CreditsStrings._(this._values, this.code);

  final Map<String, String> _values;
  final String code;

  static CreditsStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static CreditsStrings forLanguage(String code) => _all.containsKey(code)
      ? CreditsStrings._(_all[code]!, code)
      : CreditsStrings._(_all['en']!, 'en');

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// The menu entry and the sheet's title.
  String get credits => _t('credits');
  String get loading => _t('loading');
  String get notFound => _t('notFound');
  String get notFoundHint => _t('notFoundHint');
  String get unavailableHint => _t('unavailableHint');
  String get retry => _t('retry');

  String get performedBy => _t('performedBy');
  String get writtenBy => _t('writtenBy');
  String get producedBy => _t('producedBy');
  String get musicians => _t('musicians');
  String get details => _t('details');

  String get album => _t('album');
  String get released => _t('released');
  String get label => _t('label');
  String get duration => _t('duration');

  String get fromTags => _t('fromTags');
  String get fromMusicBrainz => _t('fromMusicBrainz');

  /// « Rechercher Daft Punk » (screen readers, on a name).
  String searchFor(String name) => _t('searchFor').replaceAll('{name}', name);

  /// A writing role or an instrument as MusicBrainz names it.
  String role(String value) {
    final key = 'role.${value.toLowerCase()}';
    return _values[key] ?? _all['en']![key] ?? value;
  }

  static const _all = <String, Map<String, String>>{
    'en': {
      'credits': 'Credits',
      'loading': 'Looking for credits…',
      'notFound': 'Credits not found',
      'notFoundHint': 'No credits match this song closely enough.',
      'unavailableHint': 'The credits cannot be reached right now.',
      'retry': 'Try again',
      'performedBy': 'Performed by',
      'writtenBy': 'Written by',
      'producedBy': 'Produced by',
      'musicians': 'Musicians',
      'details': 'Details',
      'album': 'Album',
      'released': 'Released',
      'label': 'Label',
      'duration': 'Duration',
      'fromTags': 'From the file’s tags',
      'fromMusicBrainz': 'Source: MusicBrainz',
      'searchFor': 'Search {name}',
      'role.writer': 'Songwriter',
      'role.composer': 'Composer',
      'role.lyricist': 'Lyricist',
      'role.producer': 'Producer',
      'role.vocals': 'Vocals',
    },
    'fr': {
      'credits': 'Crédits',
      'loading': 'Recherche des crédits…',
      'notFound': 'Crédits introuvables',
      'notFoundHint': 'Aucun crédit ne correspond assez à ce titre.',
      'unavailableHint': 'Les crédits sont injoignables pour le moment.',
      'retry': 'Réessayer',
      'performedBy': 'Interprété par',
      'writtenBy': 'Écrit par',
      'producedBy': 'Produit par',
      'musicians': 'Musiciens',
      'details': 'Détails',
      'album': 'Album',
      'released': 'Sortie',
      'label': 'Label',
      'duration': 'Durée',
      'fromTags': 'Depuis les tags du fichier',
      'fromMusicBrainz': 'Source : MusicBrainz',
      'searchFor': 'Rechercher {name}',
      'role.writer': 'Auteur-compositeur',
      'role.composer': 'Compositeur',
      'role.lyricist': 'Parolier',
      'role.producer': 'Producteur',
      'role.vocals': 'Chant',
      'role.lead vocals': 'Chant principal',
      'role.background vocals': 'Chœurs',
      'role.guitar': 'Guitare',
      'role.electric guitar': 'Guitare électrique',
      'role.acoustic guitar': 'Guitare acoustique',
      'role.bass guitar': 'Basse',
      'role.bass': 'Basse',
      'role.drums (drum set)': 'Batterie',
      'role.drums': 'Batterie',
      'role.piano': 'Piano',
      'role.keyboard': 'Claviers',
      'role.synthesizer': 'Synthétiseur',
      'role.strings': 'Cordes',
      'role.violin': 'Violon',
      'role.cello': 'Violoncelle',
      'role.percussion': 'Percussions',
      'role.saxophone': 'Saxophone',
      'role.trumpet': 'Trompette',
    },
  };
}
