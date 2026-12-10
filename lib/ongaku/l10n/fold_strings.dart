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

/// Breeze 2.4: strings of the wide player (open foldables, tablets). Kept
/// out of upstream's ARB files; falls back to English.
class FoldStrings {
  const FoldStrings._(this._values);

  final Map<String, String> _values;

  static FoldStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static FoldStrings forLanguage(String code) =>
      FoldStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// The handle between the lyrics and the queue (screen readers).
  String get resize => _t('resize');

  static const _all = <String, Map<String, String>>{
    'en': {'resize': 'Resize lyrics and queue'},
    'fr': {'resize': 'Ajuster paroles et file d’attente'},
  };
}
