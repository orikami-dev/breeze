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

/// Strings of the « Widgets » row of Paramètres > Apparence (the widgets'
/// own texts are Android resources: packages/ongaku_android). Kept out of
/// upstream's ARB files; falls back to English.
class WidgetsStrings {
  const WidgetsStrings._(this._values);

  final Map<String, String> _values;

  static WidgetsStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static WidgetsStrings forLanguage(String code) =>
      WidgetsStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get description => _t('description');
  String get artworkTint => _t('artworkTint');
  String get artworkTintHint => _t('artworkTintHint');
  String get transparency => _t('transparency');
  String get howToAdd => _t('howToAdd');

  /// Name of a step of « Transparence » (0: the most see-through).
  String transparencyStep(int step) => _t('step$step');

  /// Words the settings search finds the row by.
  List<String> get terms => [
    title,
    description,
    artworkTint,
    transparency,
    'widget',
    'accueil',
    'home screen',
  ];

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Widgets',
      'description': 'Tint and transparency',
      'artworkTint': 'Artwork tint',
      'artworkTintHint': 'Widgets take the colour of the song playing.',
      'transparency': 'Transparency',
      'step0': 'High',
      'step1': 'Medium',
      'step2': 'Low',
      'howToAdd': 'Add a widget from the phone\'s home screen.',
    },
    'fr': {
      'title': 'Widgets',
      'description': 'Teinte et transparence',
      'artworkTint': 'Teinte de la pochette',
      'artworkTintHint': 'Les widgets prennent la couleur du titre en cours.',
      'transparency': 'Transparence',
      'step0': 'Forte',
      'step1': 'Moyenne',
      'step2': 'Légère',
      'howToAdd': 'Ajoutez un widget depuis l\'écran d\'accueil du téléphone.',
    },
  };
}
