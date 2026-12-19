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
import 'package:musify/ongaku/storage/storage_breakdown.dart';

/// Breeze 3.1 « réseau »: the proxy setting, the logs preview and the
/// message of a radio's live video that does not start. Falls back to
/// English for languages not listed here.
class ReseauStrings {
  const ReseauStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static ReseauStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ReseauStrings forLanguage(String code) => _all.containsKey(code)
      ? ReseauStrings._(code, _all[code]!)
      : ReseauStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get proxyDescription => _t('proxyDescription');

  String get logsPreviewTitle => _t('logsPreviewTitle');
  String get logsPreviewHidden => _t('logsPreviewHidden');
  String logsPreviewSize(int lines, int bytes) =>
      _t('logsPreviewSize')
          .replaceAll('{lines}', '$lines')
          .replaceAll('{size}', formatBytes(bytes, language: language));
  String get logsPreviewCancel => _t('logsPreviewCancel');
  String get logsPreviewSend => _t('logsPreviewSend');

  String get liveFailedTitle => _t('liveFailedTitle');
  String get liveFailedBody => _t('liveFailedBody');
  String get liveRetry => _t('liveRetry');

  static const _all = <String, Map<String, String>>{
    'en': {
      'proxyDescription':
          'Goes through free public proxies that Breeze does not run.',
      'logsPreviewTitle': 'What will be sent',
      'logsPreviewHidden':
          'Addresses, files, titles, devices, servers and accounts are hidden.',
      'logsPreviewSize': '{lines} lines · {size}',
      'logsPreviewCancel': 'Cancel',
      'logsPreviewSend': 'Send',
      'liveFailedTitle': 'The live does not start',
      'liveFailedBody': 'Check the connection, then try again.',
      'liveRetry': 'Try again',
    },
    'fr': {
      'proxyDescription':
          'Passe par des proxys publics gratuits, que Breeze ne gère pas.',
      'logsPreviewTitle': 'Ce qui sera envoyé',
      'logsPreviewHidden': 'Adresses, fichiers, titres, appareils, serveurs et comptes sont masqués.',
      'logsPreviewSize': '{lines} lignes · {size}',
      'logsPreviewCancel': 'Annuler',
      'logsPreviewSend': 'Envoyer',
      'liveFailedTitle': 'Le direct ne démarre pas',
      'liveFailedBody': 'Vérifiez la connexion, puis réessayez.',
      'liveRetry': 'Réessayer',
    },
  };
}
