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
import 'package:musify/ongaku/cast/cast_models.dart';

/// Breeze 3.0 « Diffuser »: strings of the output list and of casting.
/// Kept out of upstream's ARB files; falls back to English.
class CastStrings {
  const CastStrings._(this._values);

  final Map<String, String> _values;

  static CastStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static CastStrings forLanguage(String code) =>
      CastStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get thisPhone => _t('thisPhone');
  String get otherOutputs => _t('otherOutputs');
  String get otherOutputsHint => _t('otherOutputsHint');
  String get devices => _t('devices');
  String get searching => _t('searching');
  String get nothingFound => _t('nothingFound');
  String get nothingFoundHint => _t('nothingFoundHint');
  String get connecting => _t('connecting');
  String get stop => _t('stop');
  String get volume => _t('volume');
  String playingOn(String device) =>
      _t('playingOn').replaceAll('{device}', device);
  String connectFailed(String device) =>
      _t('connectFailed').replaceAll('{device}', device);
  String lost(String device) => _t('lost').replaceAll('{device}', device);
  String cantPlay(String device) =>
      _t('cantPlay').replaceAll('{device}', device);
  String skipped(String device) =>
      _t('skipped').replaceAll('{device}', device);

  String kind(CastDevice device) => switch (device.type) {
    CastDeviceType.tv => _t('tv'),
    CastDeviceType.speaker => _t('speaker'),
    CastDeviceType.group => _t('group'),
  };

  String protocol(CastDevice device) =>
      device.kind == CastKind.chromecast ? 'Google Cast' : 'DLNA';

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Play on',
      'thisPhone': 'This phone',
      'otherOutputs': 'Bluetooth and more',
      'otherOutputsHint': 'Headphones, car, speakers',
      'devices': 'TVs and speakers',
      'searching': 'Searching…',
      'nothingFound': 'No device found',
      'nothingFoundHint': 'Use the same Wi-Fi as the TV.',
      'connecting': 'Connecting…',
      'stop': 'Stop',
      'volume': 'Volume',
      'playingOn': 'On {device}',
      'connectFailed': 'Could not reach {device}',
      'lost': '{device} lost. Paused on the phone.',
      'cantPlay': '{device} cannot play this. Back on the phone.',
      'skipped': '{device} cannot play this. Next song.',
      'tv': 'TV',
      'speaker': 'Speaker',
      'group': 'Group',
    },
    'fr': {
      'title': 'Diffuser',
      'thisPhone': 'Sur ce téléphone',
      'otherOutputs': 'Bluetooth et autres',
      'otherOutputsHint': 'Casque, voiture, enceintes',
      'devices': 'Téléviseurs et enceintes',
      'searching': 'Recherche…',
      'nothingFound': 'Aucun appareil trouvé',
      'nothingFoundHint': 'Utilisez le même Wi-Fi que la TV.',
      'connecting': 'Connexion…',
      'stop': 'Arrêter',
      'volume': 'Volume',
      'playingOn': 'Sur {device}',
      'connectFailed': '{device} injoignable',
      'lost': '{device} perdu. En pause sur le téléphone.',
      'cantPlay': '{device} ne lit pas ce titre. Retour au téléphone.',
      'skipped': '{device} ne lit pas ce titre. Suivant.',
      'tv': 'Téléviseur',
      'speaker': 'Enceinte',
      'group': 'Groupe',
    },
  };
}
