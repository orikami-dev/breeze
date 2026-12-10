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

/// Strings of the player gestures (Breeze 2.2). Kept out of upstream's ARB
/// files; falls back to English for languages not listed here.
class GestesStrings {
  const GestesStrings._(this._values);

  final Map<String, String> _values;

  static GestesStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static GestesStrings forLanguage(String code) =>
      GestesStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get doubleTapTitle => _t('doubleTapTitle');
  String get doubleTapDescription => _t('doubleTapDescription');
  String get shakeTitle => _t('shakeTitle');
  String get shakeDescription => _t('shakeDescription');
  List<String> get terms => _t('terms').split('|');

  static const _all = <String, Map<String, String>>{
    'en': {
      'doubleTapTitle': 'Double tap to like',
      'doubleTapDescription': 'Double tap the artwork to like the song.',
      'shakeTitle': 'Shake to skip',
      'shakeDescription': 'Shake the phone to play the next song.',
      'terms': 'gesture|gestures|double tap|shake|like|skip',
    },
    'fr': {
      'doubleTapTitle': 'Toucher deux fois',
      'doubleTapDescription':
          'Touchez deux fois la pochette pour ajouter le titre aux favoris.',
      'shakeTitle': 'Secouer pour passer',
      'shakeDescription': 'Secouez le téléphone pour passer au titre suivant.',
      'terms': 'geste|gestes|double tap|secouer|aimer|suivant|favori',
    },
  };
}
