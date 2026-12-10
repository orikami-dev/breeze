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
import 'package:musify/ongaku/routines/routine_links.dart';

/// Breeze 2.5: strings of « Commandes vocales et routines »
/// (lib/ongaku/routines/).
class RoutinesStrings {
  const RoutinesStrings._(this._values);

  final Map<String, String> _values;

  static RoutinesStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static RoutinesStrings forLanguage(String code) =>
      RoutinesStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');

  /// The page's own title, short enough for one line.
  String get pageTitle => _t('pageTitle');
  String get entryDescription => _t('entryDescription');
  String get intro => _t('intro');
  String get groupLinks => _t('groupLinks');
  String get groupHow => _t('groupHow');
  String get copy => _t('copy');
  String get copied => _t('copied');
  String get playlist => _t('playlist');
  String get playlistName => _t('playlistName');
  String get howSamsung => _t('howSamsung');
  String get howAssistant => _t('howAssistant');
  String get howApps => _t('howApps');

  /// What a listed link does.
  String label(BreezeLink link) => switch (link) {
    BreezePlayLink(:final target) => _t('play_${target.name}'),
    BreezePlaylistLink() => _t('playlist'),
    BreezeControlLink(:final command) => _t('control_${command.name}'),
    BreezeSleepLink(:final minutes) => _t(
      'sleep',
    ).replaceAll('{n}', '$minutes'),
  };

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Voice commands and routines',
      'pageTitle': 'Routines',
      'entryDescription': 'App shortcuts, routines, Google Assistant',
      'intro':
          'Touch and hold the Breeze icon for its shortcuts. These links '
          'also work in routines.',
      'groupLinks': 'Links',
      'groupHow': 'How to',
      'copy': 'Copy',
      'copied': 'Link copied',
      'playlist': 'A playlist (replace “Name”)',
      'playlistName': 'Name',
      'play_favorites': 'Favourites, shuffled',
      'play_mix': 'Daily mix',
      'play_offline': 'Offline radio',
      'control_play': 'Resume',
      'control_pause': 'Pause',
      'control_next': 'Next song',
      'control_previous': 'Previous song',
      'sleep': 'Sleep timer, {n} min',
      'howSamsung':
          'Samsung: in Modes and Routines, action Apps, then a Breeze '
          'shortcut (also for a double press of the side button).',
      'howAssistant':
          'Google Assistant: “Play Daft Punk on Breeze”. Gemini does not '
          'start Breeze; “pause” and “next” work while music plays.',
      'howApps':
          'Tasker, MacroDroid…: send the copied link (VIEW action). Sleep '
          'timer: 1 to 480 min.',
    },
    'fr': {
      'title': 'Commandes vocales et routines',
      'pageTitle': 'Routines',
      'entryDescription': 'Raccourcis, routines, Assistant Google',
      'intro':
          "Appuyez longuement sur l'icône de Breeze pour ses raccourcis. "
          'Ces liens marchent aussi dans les routines.',
      'groupLinks': 'Liens',
      'groupHow': 'Comment faire',
      'copy': 'Copier',
      'copied': 'Lien copié',
      'playlist': 'Une playlist (remplacez « Nom »)',
      'playlistName': 'Nom',
      'play_favorites': 'Favoris, lecture aléatoire',
      'play_mix': 'Mix du jour',
      'play_offline': 'Radio hors ligne',
      'control_play': 'Reprendre',
      'control_pause': 'Pause',
      'control_next': 'Titre suivant',
      'control_previous': 'Titre précédent',
      'sleep': 'Minuteur de {n} min',
      'howSamsung':
          'Samsung : dans Modes et routines, action Applications, puis un '
          'raccourci de Breeze (aussi pour le double appui du bouton '
          'latéral).',
      'howAssistant':
          'Assistant Google : « Mets Daft Punk sur Breeze ». Gemini ne lance '
          'pas Breeze ; « pause » et « suivant » marchent pendant la lecture.',
      'howApps':
          'Tasker, MacroDroid… : envoyez le lien copié (action VIEW). '
          'Minuteur : 1 à 480 min.',
    },
  };
}
