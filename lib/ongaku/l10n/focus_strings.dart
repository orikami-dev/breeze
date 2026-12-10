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

/// Breeze 2.5: strings of « Concentration » (the focus timer). Kept out of
/// upstream's ARB files; falls back to English for other languages.
class FocusStrings {
  const FocusStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static FocusStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static FocusStrings forLanguage(String code) => _all.containsKey(code)
      ? FocusStrings._(code, _all[code]!)
      : FocusStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get intro => _t('intro');
  String get work => _t('work');
  String get rest => _t('rest');
  String get done => _t('done');
  String get doneBody => _t('doneBody');
  String get paused => _t('paused');
  String get rounds => _t('rounds');
  String get length => _t('length');
  String get custom => _t('custom');
  String get music => _t('music');
  String get calm => _t('calm');
  String get calmBody => _t('calmBody');
  String get playlist => _t('playlist');
  String get radio => _t('radio');
  String get keep => _t('keep');
  String get duringBreaks => _t('duringBreaks');
  String get pauseMusic => _t('pauseMusic');
  String get lowerMusic => _t('lowerMusic');
  String get start => _t('start');
  String get stop => _t('stop');
  String get hold => _t('hold');
  String get resume => _t('resume');
  String get skip => _t('skip');
  String get again => _t('again');
  String get chimeNote => _t('chimeNote');
  String get noCalm => _t('noCalm');
  String get noPlaylist => _t('noPlaylist');
  String get noRadio => _t('noRadio');
  String get channelName => _t('channelName');
  String get channelDescription => _t('channelDescription');

  /// « 25 min ».
  String minutes(int m) => _t('minutes').replaceAll('{m}', '$m');

  /// « 25 / 5 ».
  String preset(int work, int rest) => '$work / $rest';

  /// « Tour 2 sur 4 ».
  String roundOf(int round, int total) =>
      _t('roundOf').replaceAll('{n}', '$round').replaceAll('{t}', '$total');

  /// « Fin à 10:25 ».
  String endsAt(String time) => _t('endsAt').replaceAll('{t}', time);

  /// « 1 h 40 au total ».
  String total(Duration length) {
    final minutes = length.inMinutes;
    final text = minutes >= 60
        ? '${minutes ~/ 60} h${minutes % 60 == 0 ? '' : ' ${(minutes % 60).toString().padLeft(2, '0')}'}'
        : '$minutes min';
    return _t('total').replaceAll('{t}', text);
  }

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Focus',
      'intro': 'Work and breaks, with calm music.',
      'work': 'Work',
      'rest': 'Break',
      'done': 'Done',
      'doneBody': 'Well done, the session is over.',
      'paused': 'Paused',
      'rounds': 'Rounds',
      'length': 'Length',
      'custom': 'Custom',
      'music': 'Music',
      'calm': 'Calm mix',
      'calmBody': 'Calm songs from your library.',
      'playlist': 'Playlist',
      'radio': 'Radio',
      'keep': 'Current music',
      'duringBreaks': 'During breaks',
      'pauseMusic': 'Pause',
      'lowerMusic': 'Lower',
      'start': 'Start',
      'stop': 'Stop',
      'hold': 'Pause',
      'resume': 'Resume',
      'skip': 'Skip',
      'again': 'Again',
      'chimeNote': 'A soft chime marks each step. Do Not Disturb is unchanged.',
      'noCalm': 'No songs yet: add favourites or downloads.',
      'noPlaylist': 'No playlist',
      'noRadio': 'No favourite radio',
      'channelName': 'Focus',
      'channelDescription': 'Time left in the focus session',
      'minutes': '{m} min',
      'roundOf': 'Round {n} of {t}',
      'endsAt': 'Ends at {t}',
      'total': '{t} in all',
    },
    'fr': {
      'title': 'Concentration',
      'intro': 'Travail et pauses, avec une musique calme.',
      'work': 'Travail',
      'rest': 'Pause',
      'done': 'Terminé',
      'doneBody': 'Bravo, la séance est finie.',
      'paused': 'En attente',
      'rounds': 'Tours',
      'length': 'Durée',
      'custom': 'Sur mesure',
      'music': 'Musique',
      'calm': 'Mix calme',
      'calmBody': 'Des titres calmes de votre bibliothèque.',
      'playlist': 'Playlist',
      'radio': 'Radio',
      'keep': 'Musique en cours',
      'duringBreaks': 'Pendant les pauses',
      'pauseMusic': 'Couper',
      'lowerMusic': 'Baisser',
      'start': 'Commencer',
      'stop': 'Arrêter',
      'hold': 'Suspendre',
      'resume': 'Reprendre',
      'skip': 'Passer',
      'again': 'Recommencer',
      'chimeNote':
          'Un carillon doux marque chaque étape. « Ne pas déranger » ne '
          'change pas.',
      'noCalm': 'Aucun titre : ajoutez des favoris ou des téléchargements.',
      'noPlaylist': 'Aucune playlist',
      'noRadio': 'Aucune radio en favori',
      'channelName': 'Concentration',
      'channelDescription': 'Temps restant de la séance',
      'minutes': '{m} min',
      'roundOf': 'Tour {n} sur {t}',
      'endsAt': 'Fin à {t}',
      'total': '{t} au total',
    },
  };
}
