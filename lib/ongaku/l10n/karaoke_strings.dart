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

/// Breeze 2.4: strings of the word-by-word lyrics, the lyrics card and the
/// search by lyrics. Kept out of upstream's ARB files; falls back to
/// English for languages not listed here.
class KaraokeStrings {
  const KaraokeStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static KaraokeStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static KaraokeStrings forLanguage(String code) => _all.containsKey(code)
      ? KaraokeStrings._(code, _all[code]!)
      : KaraokeStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // The lyrics view.
  String get lyricsOptions => _t('lyricsOptions');
  String get wordByWord => _t('wordByWord');
  String get wordByWordHint => _t('wordByWordHint');
  String get shareLyrics => _t('shareLyrics');

  // The lyrics card.
  String get pickLines => _t('pickLines');
  String selected(int count) =>
      _t(count > 1 ? 'selectedMany' : 'selectedOne')
          .replaceAll('{n}', '$count');
  String get formatSquare => _t('formatSquare');
  String get formatStory => _t('formatStory');
  String get share => _t('share');
  String get cardMaking => _t('cardMaking');
  String get cardFailed => _t('cardFailed');
  String get listeningOn => _t('listeningOn');

  // Search by lyrics.
  String get lyricsFilter => _t('lyricsFilter');
  String get lyricsSearching => _t('lyricsSearching');
  String get lyricsNoResults => _t('lyricsNoResults');
  String get lyricsNoResultsHint => _t('lyricsNoResultsHint');
  String get lyricsOffline => _t('lyricsOffline');
  String get lyricsMatches => _t('lyricsMatches');
  String get lyricsMaybe => _t('lyricsMaybe');

  static const _all = <String, Map<String, String>>{
    'en': {
      'lyricsOptions': 'Lyrics options',
      'wordByWord': 'Word by word',
      'wordByWordHint': 'Words light up as they are sung.',
      'shareLyrics': 'Share lyrics',
      'pickLines': 'Pick 1 to 5 lines',
      'selectedOne': '{n} line',
      'selectedMany': '{n} lines',
      'formatSquare': 'Square',
      'formatStory': 'Story',
      'share': 'Share',
      'cardMaking': 'Making the image…',
      'cardFailed': 'The image could not be made.',
      'listeningOn': 'Listening on',
      'lyricsFilter': 'Lyrics',
      'lyricsSearching': 'Searching the lyrics…',
      'lyricsNoResults': 'No song found',
      'lyricsNoResultsHint': 'Try a few more words of the song.',
      'lyricsOffline': 'Searching by lyrics needs a connection.',
      'lyricsMatches': 'With these lyrics',
      'lyricsMaybe': 'Maybe these',
    },
    'fr': {
      'lyricsOptions': 'Options des paroles',
      'wordByWord': 'Mot à mot',
      'wordByWordHint': 'Les mots s’allument quand ils sont chantés.',
      'shareLyrics': 'Partager des paroles',
      'pickLines': 'Choisissez 1 à 5 lignes',
      'selectedOne': '{n} ligne',
      'selectedMany': '{n} lignes',
      'formatSquare': 'Carré',
      'formatStory': 'Story',
      'share': 'Partager',
      'cardMaking': 'Création de l’image…',
      'cardFailed': 'L’image n’a pas pu être créée.',
      'listeningOn': 'En écoute sur',
      'lyricsFilter': 'Paroles',
      'lyricsSearching': 'Recherche dans les paroles…',
      'lyricsNoResults': 'Aucun titre trouvé',
      'lyricsNoResultsHint': 'Essayez avec quelques mots de plus.',
      'lyricsOffline': 'La recherche par paroles demande une connexion.',
      'lyricsMatches': 'Avec ces paroles',
      'lyricsMaybe': 'Peut-être',
    },
  };
}
