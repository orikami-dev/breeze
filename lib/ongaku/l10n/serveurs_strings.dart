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
import 'package:musify/ongaku/serveurs/server_net.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';

/// Strings of the music servers (Jellyfin, Navidrome / Subsonic). Kept out
/// of upstream's ARB files; English for languages not listed here.
class ServeursStrings {
  const ServeursStrings._(this._values);

  final Map<String, String> _values;

  static ServeursStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static ServeursStrings forLanguage(String code) =>
      ServeursStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String get servers => _t('servers');
  String get entryDescription => _t('entryDescription');
  String serverCount(int n) =>
      n == 1 ? _t('oneServer') : _t('servers_n').replaceAll('{n}', '$n');
  String get addServer => _t('addServer');
  String get server => _t('server');
  String get type => _t('type');
  String get typeAuto => _t('typeAuto');
  String get typeJellyfin => _t('typeJellyfin');
  String get typeSubsonic => _t('typeSubsonic');
  String get address => _t('address');
  String get addressHint => _t('addressHint');
  String get user => _t('user');
  String get password => _t('password');
  String get connect => _t('connect');
  String get connecting => _t('connecting');
  String get remove => _t('remove');
  String get removeQuestion => _t('removeQuestion');
  String get removeBody => _t('removeBody');
  String get cancel => _t('cancel');
  String get httpWarning => _t('httpWarning');
  String get emptyTitle => _t('emptyTitle');
  String get emptyBody => _t('emptyBody');
  String get offlineTitle => _t('offlineTitle');
  String get offlineBody => _t('offlineBody');
  String get unreachableBody => _t('unreachableBody');
  String get needsLoginBody => _t('needsLoginBody');
  String get retry => _t('retry');
  String get settings => _t('settings');
  String get nothing => _t('nothing');
  String get loadFailed => _t('loadFailed');
  String get artists => _t('artists');
  String get albums => _t('albums');
  String get playlists => _t('playlists');
  String get genres => _t('genres');
  String get recentlyAdded => _t('recentlyAdded');
  String get songs => _t('songs');
  String get shuffle => _t('shuffle');
  String get addToQueue => _t('addToQueue');
  String get addedToQueue => _t('addedToQueue');
  String songCount(int n) =>
      n == 1 ? _t('oneSong') : _t('songs_n').replaceAll('{n}', '$n');

  String error(ServerFailure failure) => _t('error_${failure.name}');

  String status(ServerStatus status) => _t('status_${status.name}');

  static const _all = <String, Map<String, String>>{
    'en': {
      'servers': 'Servers',
      'entryDescription': 'Jellyfin, Navidrome, Subsonic',
      'oneServer': '1 server',
      'servers_n': '{n} servers',
      'addServer': 'Add a server',
      'server': 'Server',
      'type': 'Type',
      'typeAuto': 'Auto',
      'typeJellyfin': 'Jellyfin',
      'typeSubsonic': 'Navidrome',
      'address': 'Address',
      'addressHint': '192.168.1.20:8096 or https://…',
      'user': 'User name',
      'password': 'Password',
      'connect': 'Connect',
      'connecting': 'Connecting…',
      'remove': 'Remove',
      'removeQuestion': 'Remove this server?',
      'removeBody': 'Its songs in your library will no longer play.',
      'cancel': 'Cancel',
      'httpWarning': 'http: the connection is not encrypted.',
      'emptyTitle': 'No server',
      'emptyBody': 'Add Jellyfin or Navidrome to play your own music.',
      'offlineTitle': 'Offline',
      'offlineBody': 'Servers need a connection.',
      'unreachableBody': 'Check that the server is on and reachable.',
      'needsLoginBody': 'Sign in again in Settings.',
      'retry': 'Retry',
      'settings': 'Settings',
      'nothing': 'Nothing here',
      'loadFailed': 'Could not load.',
      'artists': 'Artists',
      'albums': 'Albums',
      'playlists': 'Playlists',
      'genres': 'Genres',
      'recentlyAdded': 'Recently added',
      'songs': 'Songs',
      'shuffle': 'Shuffle',
      'addToQueue': 'Add to queue',
      'addedToQueue': 'Added to queue',
      'oneSong': '1 song',
      'songs_n': '{n} songs',
      'error_wrongPassword': 'Wrong user name or password.',
      'error_unreachable': 'Server unreachable.',
      'error_notServer': 'Not a Jellyfin or Subsonic server.',
      'error_certificate': 'Certificate refused.',
      'error_insecure': 'Outside your home network, use https.',
      'error_badAddress': 'Check the address.',
      'error_tokenRefused': 'This server refuses token login.',
      'error_offline': 'Offline mode is on.',
      'status_unknown': '',
      'status_checking': 'Checking…',
      'status_online': 'Connected',
      'status_unreachable': 'Unreachable',
      'status_needsLogin': 'Sign in again',
    },
    'fr': {
      'servers': 'Serveurs',
      'entryDescription': 'Jellyfin, Navidrome, Subsonic',
      'oneServer': '1 serveur',
      'servers_n': '{n} serveurs',
      'addServer': 'Ajouter un serveur',
      'server': 'Serveur',
      'type': 'Type',
      'typeAuto': 'Auto',
      'typeJellyfin': 'Jellyfin',
      'typeSubsonic': 'Navidrome',
      'address': 'Adresse',
      'addressHint': '192.168.1.20:8096 ou https://…',
      'user': 'Utilisateur',
      'password': 'Mot de passe',
      'connect': 'Se connecter',
      'connecting': 'Connexion…',
      'remove': 'Supprimer',
      'removeQuestion': 'Supprimer ce serveur ?',
      'removeBody': 'Ses titres de votre bibliothèque ne seront plus lus.',
      'cancel': 'Annuler',
      'httpWarning': 'http : la connexion n\'est pas chiffrée.',
      'emptyTitle': 'Aucun serveur',
      'emptyBody': 'Ajoutez Jellyfin ou Navidrome pour écouter votre musique.',
      'offlineTitle': 'Hors ligne',
      'offlineBody': 'Les serveurs demandent une connexion.',
      'unreachableBody': 'Vérifiez que le serveur est allumé et joignable.',
      'needsLoginBody': 'Reconnectez-vous dans les paramètres.',
      'retry': 'Réessayer',
      'settings': 'Paramètres',
      'nothing': 'Rien ici',
      'loadFailed': 'Chargement impossible.',
      'artists': 'Artistes',
      'albums': 'Albums',
      'playlists': 'Playlists',
      'genres': 'Genres',
      'recentlyAdded': 'Ajoutés récemment',
      'songs': 'Titres',
      'shuffle': 'Aléatoire',
      'addToQueue': 'Ajouter à la file',
      'addedToQueue': 'Ajouté à la file',
      'oneSong': '1 titre',
      'songs_n': '{n} titres',
      'error_wrongPassword': 'Utilisateur ou mot de passe incorrect.',
      'error_unreachable': 'Serveur injoignable.',
      'error_notServer': 'Ce n\'est pas un serveur Jellyfin ou Subsonic.',
      'error_certificate': 'Certificat refusé.',
      'error_insecure': 'Hors de chez vous, utilisez https.',
      'error_badAddress': 'Vérifiez l\'adresse.',
      'error_tokenRefused': 'Ce serveur refuse la connexion par jeton.',
      'error_offline': 'Le mode hors ligne est activé.',
      'status_unknown': '',
      'status_checking': 'Vérification…',
      'status_online': 'Connecté',
      'status_unreachable': 'Injoignable',
      'status_needsLogin': 'Reconnectez-vous',
    },
  };
}
