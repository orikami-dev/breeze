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

/// Strings of « Synchro entre appareils » (Breeze 3.0). Kept out of upstream's ARB
/// files; falls back to English.
class SynchroStrings {
  const SynchroStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static SynchroStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static SynchroStrings forLanguage(String code) => _all.containsKey(code)
      ? SynchroStrings._(code, _all[code]!)
      : SynchroStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;
  String get title => _t('title');
  String get pageTitle => _t('pageTitle');
  String get description => _t('description');
  String get intro => _t('intro');
  String get how => _t('how');
  String get enable => _t('enable');
  String get folder => _t('folder');
  String get chooseFolder => _t('chooseFolder');
  String get changeFolder => _t('changeFolder');
  String get pickTitle => _t('pickTitle');
  String get pickBody => _t('pickBody');
  String get pickGo => _t('pickGo');
  String get cancel => _t('cancel');
  String get now => _t('now');
  String get last => _t('last');
  String lastLine(String date) => _t('lastLine').replaceAll('{date}', date);
  String get never => _t('never');
  String get devices => _t('devices');
  String get noDevice => _t('noDevice');
  String deviceLine(String id) => _t('deviceLine').replaceAll('{id}', id);
  String received(int count) => count == 1
      ? _t('receivedOne')
      : _t('received').replaceAll('{count}', '$count');

  String ignored(int count) => count == 1
      ? _t('ignoredOne')
      : _t('ignored').replaceAll('{count}', '$count');

  String get unreachable => _t('unreachable');
  String get limit => _t('limit');
  String profileNote(String name) =>
      _t('profileNote').replaceAll('{name}', name);
  String get running => _t('running');
  String get done => _t('done');
  String get failed => _t('failed');
  String get notDue => _t('notDue');
  List<String> get terms => _t('terms').split(',');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'title': 'Sync Between Devices',
      'pageTitle': 'Device Sync',
      'description': 'Through a cloud folder, such as Google Drive.',
      'intro': 'Your favourites, playlists, history and statistics go from one device to another through a folder of your cloud.',
      'how': 'Choose the same folder on each device, and give the profile the same name.',
      'enable': 'Sync',
      'folder': 'Folder',
      'chooseFolder': 'Choose a Folder',
      'changeFolder': 'Change Folder',
      'pickTitle': 'Choose a Folder',
      'pickBody': 'Pick a folder of Google Drive or of another cloud app: each device writes one small file in it.',
      'pickGo': 'Choose',
      'cancel': 'Cancel',
      'now': 'Sync Now',
      'last': 'Last sync',
      'lastLine': 'Last sync: {date}',
      'never': 'Never',
      'devices': 'Devices seen',
      'noDevice': 'No other device yet.',
      'deviceLine': 'Device {id}',
      'received': 'Changes received from {count} devices, merged on their own.',
      'receivedOne': 'Changes received from one device, merged on their own.',
      'ignored': '{count} files left aside (damaged or from a newer app).',
      'ignoredOne': '1 file left aside (damaged or from a newer app).',
      'unreachable': 'Folder not found. Choose it again.',
      'limit': 'Your cloud app sends files when it can: a change may take a few minutes to arrive.',
      'profileNote': 'Profile “{name}”',
      'running': 'Syncing…',
      'done': 'Synced',
      'failed': 'Sync failed.',
      'notDue': 'Already synced.',
      'terms': 'sync,synchronise,drive,google drive,cloud,devices,tablet',
    },
    'fr': {
      'title': 'Synchro entre appareils',
      'pageTitle': 'Synchro',
      'description': 'Par un dossier du cloud, comme Google Drive.',
      'intro': 'Vos favoris, playlists, historique et statistiques passent d\'un appareil à l\'autre par un dossier de votre cloud.',
      'how': 'Choisissez le même dossier sur chaque appareil, et donnez au profil le même nom.',
      'enable': 'Synchroniser',
      'folder': 'Dossier',
      'chooseFolder': 'Choisir un dossier',
      'changeFolder': 'Changer de dossier',
      'pickTitle': 'Choisir un dossier',
      'pickBody': 'Choisissez un dossier de Google Drive ou d\'une autre app de cloud : chaque appareil y écrit un petit fichier.',
      'pickGo': 'Choisir',
      'cancel': 'Annuler',
      'now': 'Synchroniser maintenant',
      'last': 'Dernière synchro',
      'lastLine': 'Dernière synchro : {date}',
      'never': 'Jamais',
      'devices': 'Appareils vus',
      'noDevice': 'Aucun autre appareil pour l\'instant.',
      'deviceLine': 'Appareil {id}',
      'received': 'Changements reçus de {count} appareils, fusionnés seuls.',
      'receivedOne': 'Changements reçus d\'un appareil, fusionnés seuls.',
      'ignored': '{count} fichiers mis de côté (abîmés ou d\'une version plus récente).',
      'ignoredOne':
          '1 fichier mis de côté (abîmé ou d\'une version plus récente).',
      'unreachable': 'Dossier introuvable. Choisissez-le à nouveau.',
      'limit': 'Votre app de cloud envoie les fichiers quand elle peut : un changement peut mettre quelques minutes à arriver.',
      'profileNote': 'Profil « {name} »',
      'running': 'Synchro en cours…',
      'done': 'Synchro terminée',
      'failed': 'La synchro a échoué.',
      'notDue': 'Déjà synchronisé.',
      'terms':
          'synchro,synchroniser,drive,google drive,cloud,appareils,tablette',
    },
  };
}
