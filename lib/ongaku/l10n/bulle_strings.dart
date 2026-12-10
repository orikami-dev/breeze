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

/// Breeze 2.4: strings of the lyrics outside the app (« Paroles
/// flottantes », « Paroles sur l'écran verrouillé »). Kept out of upstream's
/// ARB files; falls back to English for languages not listed here.
class BulleStrings {
  const BulleStrings._(this._values);

  final Map<String, String> _values;

  static BulleStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static BulleStrings forLanguage(String code) =>
      BulleStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get groupLyrics => _t('groupLyrics');
  String get floatingTitle => _t('floatingTitle');
  String get floatingDescription => _t('floatingDescription');
  String get textSize => _t('textSize');
  String get sizeSmall => _t('sizeSmall');
  String get sizeMedium => _t('sizeMedium');
  String get sizeLarge => _t('sizeLarge');
  String get lockTitle => _t('lockTitle');
  String get lockDescription => _t('lockDescription');
  String get permissionTitle => _t('permissionTitle');
  String get permissionBody => _t('permissionBody');
  String get permissionOpen => _t('permissionOpen');
  String get cancel => _t('cancel');
  String get permissionDenied => _t('permissionDenied');
  String get close => _t('close');
  String get openPlayer => _t('openPlayer');
  List<String> get terms => _t('terms').split('|');

  static const _all = <String, Map<String, String>>{
    'en': {
      'groupLyrics': 'Lyrics',
      'floatingTitle': 'Floating lyrics',
      'floatingDescription': 'The current line over other apps.',
      'textSize': 'Text size',
      'sizeSmall': 'Small',
      'sizeMedium': 'Medium',
      'sizeLarge': 'Large',
      'lockTitle': 'Lyrics on the lock screen',
      'lockDescription': 'The current line replaces the artist.',
      'permissionTitle': 'Floating lyrics',
      'permissionBody':
          'To show lyrics over other apps, allow Breeze to display over '
          'other apps on the next screen.',
      'permissionOpen': 'Continue',
      'cancel': 'Cancel',
      'permissionDenied': 'Permission not granted.',
      'close': 'Close',
      'openPlayer': 'Open Breeze',
      'terms':
          'lyrics|floating|bubble|overlay|lock screen|karaoke|paroles|bulle',
    },
    'fr': {
      'groupLyrics': 'Paroles',
      'floatingTitle': 'Paroles flottantes',
      'floatingDescription': 'La ligne en cours par-dessus les autres apps.',
      'textSize': 'Taille du texte',
      'sizeSmall': 'Petite',
      'sizeMedium': 'Moyenne',
      'sizeLarge': 'Grande',
      'lockTitle': "Paroles sur l'écran verrouillé",
      'lockDescription': "La ligne en cours remplace l'artiste.",
      'permissionTitle': 'Paroles flottantes',
      'permissionBody':
          'Pour afficher les paroles par-dessus les autres apps, autorisez '
          "Breeze à s'afficher par-dessus sur l'écran suivant.",
      'permissionOpen': 'Continuer',
      'cancel': 'Annuler',
      'permissionDenied': 'Autorisation non accordée.',
      'close': 'Fermer',
      'openPlayer': 'Ouvrir Breeze',
      'terms':
          'paroles|flottantes|bulle|écran verrouillé|karaoké|lyrics|'
          'superposition',
    },
  };
}
