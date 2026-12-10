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

/// Breeze 2.4: strings of « Pochette animée » and « Couleurs de la
/// pochette » (Paramètres > Apparence). Kept out of upstream's ARB files;
/// falls back to English.
class VisuelStrings {
  const VisuelStrings._(this._values);

  final Map<String, String> _values;

  static VisuelStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static VisuelStrings forLanguage(String code) =>
      VisuelStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get artworkColors => _t('artworkColors');
  String get artworkColorsHint => _t('artworkColorsHint');
  String get animatedArtwork => _t('animatedArtwork');
  String get animatedArtworkHint => _t('animatedArtworkHint');
  String get never => _t('never');
  String get wifi => _t('wifi');
  String get always => _t('always');
  String get alwaysHint => _t('alwaysHint');

  /// Words the settings search finds « Couleurs de la pochette » by.
  List<String> get artworkColorsTerms => [
    artworkColors,
    artworkColorsHint,
    'couleur',
    'colour',
    'color',
    'pochette',
    'artwork',
    'cover',
  ];

  /// Words the settings search finds « Pochette animée » by.
  List<String> get animatedArtworkTerms => [
    animatedArtwork,
    animatedArtworkHint,
    'pochette',
    'artwork',
    'cover',
    'clip',
    'vidéo',
    'video',
    'canvas',
  ];

  static const _all = <String, Map<String, String>>{
    'en': {
      'artworkColors': 'Artwork colours',
      'artworkColorsHint': 'The app takes the colour of the song playing.',
      'animatedArtwork': 'Animated artwork',
      'animatedArtworkHint': 'A short silent loop of the music video.',
      'never': 'Never',
      'wifi': 'Wi-Fi',
      'always': 'Always',
      'alwaysHint': 'Never while saving data.',
    },
    'fr': {
      'artworkColors': 'Couleurs de la pochette',
      'artworkColorsHint': 'L\'app prend la couleur du titre en cours.',
      'animatedArtwork': 'Pochette animée',
      'animatedArtworkHint': 'Un court extrait muet du clip, en boucle.',
      'never': 'Jamais',
      'wifi': 'Wi-Fi',
      'always': 'Toujours',
      'alwaysHint': 'Jamais en économie de données.',
    },
  };
}
