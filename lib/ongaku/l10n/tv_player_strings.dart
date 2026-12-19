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

  static const _all = <String, Map<String, String>>{
    'en': {
      'nothingNext': 'Nothing up next',
      'removeFromQueue': 'Remove from queue',
      'moveUp': 'Move up',
      'moveDown': 'Move down',
      'scrollHint': '↑ ↓ to scroll',
    },
    'fr': {
      'nothingNext': 'Rien à suivre',
      'removeFromQueue': 'Retirer de la file',
      'moveUp': 'Monter',
      'moveDown': 'Descendre',
      'scrollHint': '↑ ↓ pour défiler',
    },
  };
}
