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
import 'package:musify/ongaku/tags/tag_batch.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_patch.dart';

/// Breeze 2.5: strings of « Modifier les infos » (lib/ongaku/tags/).
class TagsStrings {
  const TagsStrings._(this._values);

  final Map<String, String> _values;

  static TagsStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static TagsStrings forLanguage(String code) =>
      TagsStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get editInfo => _t('editInfo');
  String get actEdit => _t('actEdit');
  String get save => _t('save');
  String get cancel => _t('cancel');
  String get several => _t('several');
  String songsCount(int n) =>
      (n == 1 ? _t('song1') : _t('songN')).replaceAll('{n}', '$n');

  String field(TagField field) => _t('f_${field.name}');

  String get cover => _t('cover');
  String get chooseImage => _t('chooseImage');
  String get findCover => _t('findCover');
  String get coverNotFound => _t('coverNotFound');
  String get coverNotImage => _t('coverNotImage');
  String get coverKept => _t('coverKept');

  String get tools => _t('tools');
  String get numberTracks => _t('numberTracks');
  String get numberTracksBody => _t('numberTracksBody');
  String get titleFromName => _t('titleFromName');
  String get titleFromNameBody => _t('titleFromNameBody');
  String titleFromNameApplied(int n) =>
      _t('titleFromNameApplied').replaceAll('{n}', '$n');
  String pattern(FilenamePattern p) => _t('p_${p.name}');
  String get preview => _t('preview');
  String get noMatch => _t('noMatch');
  String get apply => _t('apply');
  String matched(int n, int total) =>
      _t('matched').replaceAll('{n}', '$n').replaceAll('{total}', '$total');

  String skippedNote(int n) =>
      (n == 1 ? _t('skipped1') : _t('skippedN')).replaceAll('{n}', '$n');
  String get cannotEdit => _t('cannotEdit');
  String reason(TagSkipReason r) => _t('r_${r.name}');
  String get askNote => _t('askNote');

  String get writing => _t('writing');
  String writingProgress(int done, int total) =>
      _t('writingProgress')
          .replaceAll('{done}', '$done')
          .replaceAll('{total}', '$total');
  String get stop => _t('stop');
  String get saved => _t('saved');
  String savedSome(int written, int skipped) =>
      _t('savedSome')
          .replaceAll('{written}', '$written')
          .replaceAll('{skipped}', '$skipped');
  String get nothingSaved => _t('nothingSaved');
  String get nothingChanged => _t('nothingChanged');
  String get loading => _t('loading');

  static const _all = <String, Map<String, String>>{
    'en': {
      'editInfo': 'Edit info',
      'actEdit': 'Info',
      'save': 'Save',
      'cancel': 'Cancel',
      'several': 'Multiple values',
      'song1': '1 song',
      'songN': '{n} songs',
      'f_title': 'Title',
      'f_artist': 'Artist',
      'f_album': 'Album',
      'f_albumArtist': 'Album artist',
      'f_year': 'Year',
      'f_track': 'Track',
      'f_genre': 'Genre',
      'cover': 'Cover',
      'chooseImage': 'Choose an image',
      'findCover': 'Find the cover',
      'coverNotFound': 'No cover found',
      'coverNotImage': 'This image cannot be used',
      'coverKept': 'Current cover',
      'tools': 'Tools',
      'numberTracks': 'Number the tracks',
      'numberTracksBody': 'In the order of the list.',
      'titleFromName': 'Title from file name',
      'titleFromNameBody': 'Reads the title in the file name.',
      'titleFromNameApplied': 'Applied to {n} songs',
      'p_artistTitle': 'Artist - Title',
      'p_numberTitle': 'NN Title',
      'p_numberArtistTitle': 'NN - Artist - Title',
      'preview': 'Preview',
      'noMatch': 'Does not match',
      'apply': 'Apply',
      'matched': '{n} of {total} match',
      'skipped1': '1 file cannot be edited and will be skipped.',
      'skippedN': '{n} files cannot be edited and will be skipped.',
      'cannotEdit': 'This file cannot be edited.',
      'r_format': 'Format not supported (MP3 and FLAC only)',
      'r_layout': 'Unusual tag, left as it is',
      'r_damaged': 'Tag unreadable, left as it is',
      'r_tooLarge': 'File too large',
      'r_access': 'Access refused',
      'askNote': 'Android will ask you to allow the change.',
      'writing': 'Saving…',
      'writingProgress': '{done} of {total}',
      'stop': 'Stop',
      'saved': 'Info saved',
      'savedSome': '{written} saved, {skipped} skipped',
      'nothingSaved': 'Nothing was changed',
      'nothingChanged': 'No change to save',
      'loading': 'Reading the files…',
    },
    'fr': {
      'editInfo': 'Modifier les infos',
      'actEdit': 'Infos',
      'save': 'Enregistrer',
      'cancel': 'Annuler',
      'several': 'Plusieurs valeurs',
      'song1': '1 titre',
      'songN': '{n} titres',
      'f_title': 'Titre',
      'f_artist': 'Artiste',
      'f_album': 'Album',
      'f_albumArtist': "Artiste de l'album",
      'f_year': 'Année',
      'f_track': 'Piste',
      'f_genre': 'Genre',
      'cover': 'Pochette',
      'chooseImage': 'Choisir une image',
      'findCover': 'Chercher la pochette',
      'coverNotFound': 'Aucune pochette trouvée',
      'coverNotImage': 'Cette image ne peut pas servir',
      'coverKept': 'Pochette actuelle',
      'tools': 'Outils',
      'numberTracks': 'Numéroter les pistes',
      'numberTracksBody': "Dans l'ordre de la liste.",
      'titleFromName': 'Titre depuis le nom du fichier',
      'titleFromNameBody': 'Lit le titre dans le nom du fichier.',
      'titleFromNameApplied': 'Appliqué à {n} titres',
      'p_artistTitle': 'Artiste - Titre',
      'p_numberTitle': 'NN Titre',
      'p_numberArtistTitle': 'NN - Artiste - Titre',
      'preview': 'Aperçu',
      'noMatch': 'Ne correspond pas',
      'apply': 'Appliquer',
      'matched': '{n} sur {total} correspondent',
      'skipped1': 'Un fichier ne peut pas être modifié : il sera ignoré.',
      'skippedN':
          '{n} fichiers ne peuvent pas être modifiés : ils seront '
          'ignorés.',
      'cannotEdit': 'Ce fichier ne peut pas être modifié.',
      'r_format': 'Format non pris en charge (MP3 et FLAC seulement)',
      'r_layout': 'Étiquette inhabituelle, laissée telle quelle',
      'r_damaged': 'Étiquette illisible, laissée telle quelle',
      'r_tooLarge': 'Fichier trop volumineux',
      'r_access': 'Accès refusé',
      'askNote': 'Android vous demandera d’autoriser la modification.',
      'writing': 'Enregistrement…',
      'writingProgress': '{done} sur {total}',
      'stop': 'Arrêter',
      'saved': 'Infos enregistrées',
      'savedSome': '{written} enregistrés, {skipped} ignorés',
      'nothingSaved': 'Rien n’a été modifié',
      'nothingChanged': 'Aucun changement',
      'loading': 'Lecture des fichiers…',
    },
  };
}
