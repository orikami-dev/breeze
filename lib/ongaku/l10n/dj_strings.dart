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

/// Breeze 3.0: strings of « Mix DJ » (lib/ongaku/dj/). Kept out of
/// upstream's ARB files; falls back to English for other languages.
class DjStrings {
  const DjStrings._(this._values);

  final Map<String, String> _values;

  static DjStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static DjStrings forLanguage(String code) =>
      DjStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// The mode of « Enchaînement », the queue's switch and badge.
  String get mixDj => _t('mixDj');

  /// Under « Enchaînement » when « Mix DJ » is chosen.
  String get mixDjHelp => _t('mixDjHelp');

  /// The badge between two songs, for screen readers.
  String get badgeLabel => _t('badgeLabel');

  /// The queue's switch, for screen readers.
  String get toggleOn => _t('toggleOn');
  String get toggleOff => _t('toggleOff');

  static const _all = <String, Map<String, String>>{
    'en': {
      'mixDj': 'DJ Mix',
      'mixDjHelp': 'Songs blend on the beat, like a DJ.',
      'badgeLabel': 'Mixed on the beat with the song before',
      'toggleOn': 'DJ Mix on',
      'toggleOff': 'DJ Mix off',
    },
    'fr': {
      'mixDj': 'Mix DJ',
      'mixDjHelp': 'Les titres s’enchaînent sur le tempo, comme un DJ.',
      'badgeLabel': 'Enchaîné sur le tempo avec le titre précédent',
      'toggleOn': 'Mix DJ activé',
      'toggleOff': 'Mix DJ désactivé',
    },
  };
}
