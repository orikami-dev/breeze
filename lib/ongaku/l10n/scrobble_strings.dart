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

/// Strings of the Scrobbling page (Breeze 2.1). Kept out of upstream's ARB
/// files; falls back to English for languages not listed here.
class ScrobbleStrings {
  const ScrobbleStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static ScrobbleStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ScrobbleStrings forLanguage(String code) => _all.containsKey(code)
      ? ScrobbleStrings._(code, _all[code]!)
      : ScrobbleStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get title => _t('title');
  String get entryDescription => _t('entryDescription');
  String get rule => _t('rule');
  String get connect => _t('connect');
  String get disconnect => _t('disconnect');
  String connectedAs(String name) =>
      _t('connectedAs').replaceAll('{name}', name);
  String get expired => _t('expired');
  String get listenBrainzHint => _t('listenBrainzHint');
  String get tokenLabel => _t('tokenLabel');
  String get tokenHelp => _t('tokenHelp');
  String get tokenRefused => _t('tokenRefused');
  String get lastFmHint => _t('lastFmHint');
  String get username => _t('username');
  String get password => _t('password');
  String get passwordNote => _t('passwordNote');
  String get loginRefused => _t('loginRefused');
  String get networkError => _t('networkError');
  String get cancel => _t('cancel');
  String get groupSending => _t('groupSending');
  String get pause => _t('pause');
  String get pauseDescription => _t('pauseDescription');
  String get pending => _t('pending');
  String get pendingDescription => _t('pendingDescription');
  String disconnectQuestion(String service) =>
      _t('disconnectQuestion').replaceAll('{service}', service);
  String get disconnectBody => _t('disconnectBody');

  static const _all = <String, Map<String, String>>{
    'en': {
      'title': 'Scrobbling',
      'entryDescription': 'Send your listens to ListenBrainz or Last.fm.',
      'rule': 'Sent after half the song or 4 minutes. No podcasts or radios.',
      'connect': 'Connect',
      'disconnect': 'Disconnect',
      'connectedAs': 'Connected as {name}',
      'expired': 'Sign-in expired. Connect again.',
      'listenBrainzHint': 'With your user token.',
      'tokenLabel': 'User token',
      'tokenHelp': 'On listenbrainz.org, in Settings.',
      'tokenRefused': 'Token refused.',
      'lastFmHint': 'With your Last.fm account.',
      'username': 'Username',
      'password': 'Password',
      'passwordNote': 'Your password is not kept.',
      'loginRefused': 'Wrong username or password.',
      'networkError': 'No connection. Try again.',
      'cancel': 'Cancel',
      'groupSending': 'Sending',
      'pause': 'Pause',
      'pauseDescription': 'Nothing is sent.',
      'pending': 'Waiting',
      'pendingDescription': 'Sent as soon as possible.',
      'disconnectQuestion': 'Disconnect {service}?',
      'disconnectBody': 'Listens still waiting for it are deleted.',
    },
    'fr': {
      'title': 'Scrobbling',
      'entryDescription': 'Envoyez vos écoutes à ListenBrainz ou Last.fm.',
      'rule':
          'Envoyé après la moitié du titre ou 4 minutes. '
          'Sans podcasts ni radios.',
      'connect': 'Se connecter',
      'disconnect': 'Se déconnecter',
      'connectedAs': 'Connecté : {name}',
      'expired': 'Connexion expirée. Reconnectez-vous.',
      'listenBrainzHint': 'Avec votre jeton utilisateur.',
      'tokenLabel': 'Jeton utilisateur',
      'tokenHelp': 'Sur listenbrainz.org, dans Paramètres.',
      'tokenRefused': 'Jeton refusé.',
      'lastFmHint': 'Avec votre compte Last.fm.',
      'username': "Nom d'utilisateur",
      'password': 'Mot de passe',
      'passwordNote': "Le mot de passe n'est pas gardé.",
      'loginRefused': 'Nom ou mot de passe incorrect.',
      'networkError': 'Pas de connexion. Réessayez.',
      'cancel': 'Annuler',
      'groupSending': 'Envoi',
      'pause': 'Mettre en pause',
      'pauseDescription': "Rien n'est envoyé.",
      'pending': 'En attente',
      'pendingDescription': 'Envoyées dès que possible.',
      'disconnectQuestion': 'Déconnecter {service} ?',
      'disconnectBody': 'Les écoutes en attente pour ce service sont effacées.',
    },
  };
}
