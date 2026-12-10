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

/// Strings of « Reprendre la lecture » (Settings > Lecture). Kept out of
/// upstream's ARB files; falls back to English for other languages.
class RepriseStrings {
  const RepriseStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static RepriseStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static RepriseStrings forLanguage(String code) => _all.containsKey(code)
      ? RepriseStrings._(code, _all[code]!)
      : RepriseStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get description => _t('description');

  /// Extra words the settings search finds the row by.
  List<String> get terms => _t('terms').split('|');

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Resume on open',
      'description': 'Your last song comes back, paused, when you reopen.',
      'terms': 'resume|resume playback|last song|restore|queue',
    },
    'fr': {
      'title': 'Reprise à l’ouverture',
      'description': 'Le dernier titre revient, en pause, à la réouverture.',
      'terms': 'reprise|reprendre la lecture|dernier titre|file d’attente',
    },
  };
}
