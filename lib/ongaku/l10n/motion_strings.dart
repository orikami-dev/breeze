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

/// Strings of Breeze 2.1's motion (the full-screen video's way out). Kept
/// out of upstream's ARB files; falls back to English.
class MotionStrings {
  const MotionStrings._(this._values);

  final Map<String, String> _values;

  static MotionStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static MotionStrings forLanguage(String code) =>
      MotionStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// Shown for a moment when the video opens full screen.
  String get tapToGoBack => _t('tapToGoBack');

  static const _all = {
    'en': {'tapToGoBack': 'Tap or swipe down to go back'},
    'fr': {'tapToGoBack': 'Touchez ou glissez vers le bas pour revenir'},
    'es': {'tapToGoBack': 'Toca o desliza hacia abajo para volver'},
  };
}
