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

/// Breeze 3.0: strings of the TV layout (lib/ongaku/tv/). Kept out of the
/// upstream ARB files; falls back to English.
class TvStrings {
  const TvStrings._(this._values);

  final Map<String, String> _values;

  static TvStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static TvStrings forLanguage(String code) =>
      TvStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key] ?? key;

  /// The rail's entry to the player.
  String get nowPlaying => _t('nowPlaying');

  /// Prompt of the speech recognition screen (remote's search key).
  String get voicePrompt => _t('voicePrompt');

  static const _all = <String, Map<String, String>>{
    'en': {'nowPlaying': 'Now Playing', 'voicePrompt': 'Search for music'},
    'fr': {'nowPlaying': 'À l’écoute', 'voicePrompt': 'Chercher de la musique'},
    'de': {'nowPlaying': 'Läuft gerade', 'voicePrompt': 'Musik suchen'},
    'es': {'nowPlaying': 'Sonando', 'voicePrompt': 'Buscar música'},
    'it': {'nowPlaying': 'In riproduzione', 'voicePrompt': 'Cerca musica'},
    'pt': {'nowPlaying': 'A tocar', 'voicePrompt': 'Procurar música'},
  };
}
