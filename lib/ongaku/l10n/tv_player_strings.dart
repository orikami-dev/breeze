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

/// Breeze 3.1.1: strings of the TV player's lyrics and queue panels
/// (lib/ongaku/tv/tv_player*.dart). Kept out of upstream's ARB files;
/// falls back to English.
class TvPlayerStrings {
  const TvPlayerStrings._(this._values);

  final Map<String, String> _values;

  static TvPlayerStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static TvPlayerStrings forLanguage(String code) =>
      TvPlayerStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// The queue panel when nothing follows the song playing.
  String get nothingNext => _t('nothingNext');

  /// Actions of a queue row (OK held, or the menu key).
  String get removeFromQueue => _t('removeFromQueue');
  String get moveUp => _t('moveUp');
  String get moveDown => _t('moveDown');

  /// Under the lyrics panel while it has the remote.
  String get scrollHint => _t('scrollHint');

  /// Breeze 3.3: the « Clip » button (Cirrus) and why nothing opened.
  String get clip => _t('clip');
  String get clipSearching => _t('clipSearching');
  String get clipNone => _t('clipNone');
  String get clipLimited => _t('clipLimited');
  String get clipFailed => _t('clipFailed');

  /// « Écouter dans Breeze » (Cirrus): the song could not be read.
  String get linkFailed => _t('linkFailed');

  static const _all = <String, Map<String, String>>{
    'en': {
      'nothingNext': 'Nothing up next',
      'removeFromQueue': 'Remove from queue',
      'moveUp': 'Move up',
      'moveDown': 'Move down',
      'scrollHint': '↑ ↓ to scroll',
      'clip': 'Video',
      'clipSearching': 'Searching…',
      'clipNone': 'No video for this song.',
      'clipLimited':
          'YouTube is limiting requests. Try again in a few minutes.',
      'clipFailed': "Couldn't open the video.",
      'linkFailed': "Couldn't play this song.",
    },
    'fr': {
      'nothingNext': 'Rien à suivre',
      'removeFromQueue': 'Retirer de la file',
      'moveUp': 'Monter',
      'moveDown': 'Descendre',
      'scrollHint': '↑ ↓ pour défiler',
      'clip': 'Clip',
      'clipSearching': 'Recherche…',
      'clipNone': 'Pas de clip pour ce titre.',
      'clipLimited':
          'YouTube limite les demandes. Réessayez dans quelques minutes.',
      'clipFailed': "Le clip n'a pas pu s'ouvrir.",
      'linkFailed': 'Ce titre est illisible.',
    },
  };
}
