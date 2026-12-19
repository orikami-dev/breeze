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
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:ongaku_sound/ongaku_sound.dart' show OutputType;

/// Breeze 2.5: strings of « Appareils audio » (pause at removal, play on
/// connection, automatic equalizer). Kept out of upstream's ARB files;
/// falls back to English for languages not listed here.
class CasqueStrings {
  const CasqueStrings._(this._values);

  final Map<String, String> _values;

  static CasqueStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static CasqueStrings forLanguage(String code) =>
      CasqueStrings._(_all[code] ?? _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  // The row in Settings > Son.
  String get group => _t('group');
  String get title => _t('title');
  String get rowDescription => _t('rowDescription');
  String proposedFor(String device) =>
      _t('proposedFor').replaceAll('{device}', device);
  List<String> get terms => _t('terms').split('|');

  // The page.
  String get groupRemoval => _t('groupRemoval');
  String get pauseTitle => _t('pauseTitle');
  String get pauseDescription => _t('pauseDescription');
  String get always => _t('always');
  String get resumeTitle => _t('resumeTitle');
  String get resumeDescription => _t('resumeDescription');
  String get groupDevices => _t('groupDevices');
  String get noDevices => _t('noDevices');
  String get connected => _t('connected');
  String get groupConnect => _t('groupConnect');
  String get backgroundTitle => _t('backgroundTitle');
  String get backgroundDescription => _t('backgroundDescription');
  String get connectNote => _t('connectNote');
  String get batteryTitle => _t('batteryTitle');
  String get batteryBody => _t('batteryBody');
  String get batteryNote => _t('batteryNote');
  String get permissionTitle => _t('permissionTitle');
  String get permissionBody => _t('permissionBody');
  String get permissionDenied => _t('permissionDenied');
  String get continueLabel => _t('continue');
  String get cancel => _t('cancel');

  // One device.
  String get bluetooth => _t('bluetooth');
  String get wired => _t('wired');
  String get wiredName => _t('wiredName');
  String get bluetoothName => _t('bluetoothName');
  String get onConnect => _t('onConnect');
  String get shuffle => _t('shuffle');
  String get choosePlaylist => _t('choosePlaylist');
  String get noPlaylists => _t('noPlaylists');
  String get autoEq => _t('autoEq');
  String get none => _t('none');
  String get off => _t('off');
  String get kindTitle => _t('kindTitle');
  String get forget => _t('forget');
  String get forgetQuestion => _t('forgetQuestion');
  String get forgetBody => _t('forgetBody');
  String get unknownDevice => _t('unknownDevice');

  String action(ConnectAction action) => _t('action_${action.name}');
  String kind(CasqueKind kind) => _t('kind_${kind.name}');
  String form(AutoEqForm form) => _t('form_${form.name}');

  /// What the device does when it connects, in a few words.
  String ruleLabel(ConnectRule rule) =>
      rule.action == ConnectAction.playlist && rule.playlistTitle.isNotEmpty
      ? rule.playlistTitle
      : action(rule.action);

  /// The name shown for a device ([name] as Android gives it).
  String deviceName(OutputType type, String name) => name.trim().isNotEmpty
      ? name.trim()
      : type == OutputType.wired
      ? wiredName
      : bluetoothName;

  // The model picker.
  String get pickerTitle => _t('pickerTitle');
  String get searchHint => _t('searchHint');
  String get noModel => _t('noModel');
  String get noProfile => _t('noProfile');
  String get profileApplied => _t('profileApplied');
  String get profileFailed => _t('profileFailed');
  String get profileMissing => _t('profileMissing');
  String get refreshList => _t('refreshList');
  String get listRefreshed => _t('listRefreshed');
  String get listFailed => _t('listFailed');
  String get credit => _t('credit');
  String get needsAndroid9 => _t('needsAndroid9');

  // The proposal and the equalizer's chip.
  String get proposalTitle => _t('proposalTitle');
  String get apply => _t('apply');
  String get chooseOther => _t('chooseOther');
  String get noThanks => _t('noThanks');
  String profileChip(String model) =>
      _t('profileChip').replaceAll('{model}', model);
  String proposedChip(String model) =>
      _t('proposedChip').replaceAll('{model}', model);
  String get chooseProfile => _t('chooseProfile');
  String get profileOnHint => _t('profileOnHint');
  String get profileOffHint => _t('profileOffHint');

  static const _all = <String, Map<String, String>>{
    'en': {
      'group': 'Outputs',
      'title': 'Audio devices',
      'rowDescription': 'Headphones, earbuds, speakers, car.',
      'proposedFor': 'Profile proposed for {device}',
      'terms':
          'headphones|earbuds|bluetooth|speaker|car|autoplay|connect|'
          'unplug|autoeq|profile|pause|resume',
      'groupRemoval': 'Headphones removed',
      'pauseTitle': 'Pause on removal',
      'pauseDescription': 'The phone speaker never takes over.',
      'always': 'Always',
      'resumeTitle': 'Resume on return',
      'resumeDescription':
          'Goes on if the headphones come back within 5 minutes.',
      'groupDevices': 'Known devices',
      'noDevices': 'Connect headphones or a speaker: they show up here.',
      'connected': 'Connected',
      'groupConnect': 'Play on connection',
      'backgroundTitle': 'Even when closed',
      'backgroundDescription':
          'With Bluetooth, starts even when Breeze is closed.',
      'connectNote':
          'Chosen per device. Without this option, playback starts while '
          'Breeze is open or shown in the notifications.',
      'batteryTitle': 'Unrestricted battery',
      'batteryBody': 'Otherwise Android may block the start.',
      'batteryNote':
          'In Breeze’s Android settings: Battery > Unrestricted. When '
          'Android blocks the start, a notification offers to start playback.',
      'permissionTitle': 'Nearby devices',
      'permissionBody':
          'To start when a Bluetooth device connects, Android asks for the '
          '"Nearby devices" permission.',
      'permissionDenied': 'Permission not granted.',
      'continue': 'Continue',
      'cancel': 'Cancel',
      'bluetooth': 'Bluetooth',
      'wired': 'Wired',
      'wiredName': 'Wired headphones',
      'bluetoothName': 'Bluetooth device',
      'onConnect': 'On connection',
      'shuffle': 'Shuffle',
      'choosePlaylist': 'A playlist',
      'noPlaylists': 'No playlist yet.',
      'autoEq': 'Automatic equalizer',
      'none': 'None',
      'off': 'Off',
      'kindTitle': 'Type',
      'forget': 'Forget',
      'forgetQuestion': 'Forget this device?',
      'forgetBody': 'Its choices are deleted.',
      'unknownDevice': 'This device is no longer known.',
      'action_nothing': 'Nothing',
      'action_resume': 'Resume',
      'action_playlist': 'Playlist',
      'action_favorites': 'Favourites',
      'action_dailyMix': 'Daily mix',
      'action_downloads': 'Downloads',
      'kind_headphones': 'Headphones',
      'kind_earbuds': 'Earbuds',
      'kind_speaker': 'Speaker',
      'kind_car': 'Car',
      'form_overEar': 'Headphones',
      'form_inEar': 'In-ear',
      'form_earbud': 'Earbuds',
      'pickerTitle': 'Model',
      'searchHint': 'Search a model',
      'noModel': 'No model found.',
      'noProfile': 'No profile',
      'profileApplied': 'Profile applied.',
      'profileFailed': 'Profile unavailable. Check the connection.',
      'profileMissing': 'Profile not found. Refresh the list.',
      'refreshList': 'Refresh the list',
      'listRefreshed': 'List up to date.',
      'listFailed': 'The list could not be refreshed.',
      'credit':
          'Corrections from the AutoEq project by Jaakko Pasanen (MIT '
          'licence), from the measurements of their authors. Fetched from '
          'GitHub when you choose a model.',
      'needsAndroid9': 'Needs Android 9 or later.',
      'proposalTitle': 'Proposed profile',
      'apply': 'Apply',
      'chooseOther': 'Another model',
      'noThanks': 'No thanks',
      'profileChip': 'Profile: {model}',
      'proposedChip': 'Proposed: {model}',
      'chooseProfile': 'Headphone profile',
      'profileOnHint': 'Corrects these headphones; your settings add to it.',
      'profileOffHint': 'Profile off. Tap to turn it back on.',
    },
    'fr': {
      'group': 'Sorties',
      'title': 'Appareils audio',
      'rowDescription': 'Casques, écouteurs, enceintes, voiture.',
      'proposedFor': 'Profil proposé pour {device}',
      'terms':
          'casque|écouteurs|bluetooth|enceinte|voiture|connexion|'
          'débrancher|autoeq|profil|pause|reprise|lecture automatique',
      'groupRemoval': 'Casque retiré',
      'pauseTitle': 'Pause au retrait',
      'pauseDescription': 'Le haut-parleur ne prend jamais le relais.',
      'always': 'Toujours',
      'resumeTitle': 'Reprise au retour',
      'resumeDescription': 'Reprend si le casque revient dans les 5 minutes.',
      'groupDevices': 'Appareils connus',
      'noDevices': 'Branchez un casque ou une enceinte : il apparaît ici.',
      'connected': 'Connecté',
      'groupConnect': 'Lecture à la connexion',
      'backgroundTitle': 'Même app fermée',
      'backgroundDescription':
          'En Bluetooth, démarre aussi quand Breeze est fermé.',
      'connectNote':
          'Se choisit pour chaque appareil. Sans cette option, la lecture '
          'démarre quand Breeze est ouvert ou présent dans les notifications.',
      'batteryTitle': 'Batterie non restreinte',
      'batteryBody': 'Sinon, Android peut bloquer le démarrage.',
      'batteryNote':
          'Dans les réglages Android de Breeze : Batterie > Non restreinte. '
          'Si Android bloque le démarrage, une notification vous propose '
          'de lancer la lecture.',
      'permissionTitle': 'Appareils à proximité',
      'permissionBody':
          'Pour démarrer quand un appareil Bluetooth se connecte, Android '
          "demande l'autorisation « Appareils à proximité ».",
      'permissionDenied': 'Autorisation non accordée.',
      'continue': 'Continuer',
      'cancel': 'Annuler',
      'bluetooth': 'Bluetooth',
      'wired': 'Filaire',
      'wiredName': 'Casque filaire',
      'bluetoothName': 'Appareil Bluetooth',
      'onConnect': 'À la connexion',
      'shuffle': 'Lecture aléatoire',
      'choosePlaylist': 'Une playlist',
      'noPlaylists': 'Aucune playlist pour le moment.',
      'autoEq': 'Égaliseur automatique',
      'none': 'Aucun',
      'off': 'Désactivé',
      'kindTitle': 'Type',
      'forget': 'Oublier',
      'forgetQuestion': 'Oublier cet appareil ?',
      'forgetBody': 'Ses choix sont supprimés.',
      'unknownDevice': "Cet appareil n'est plus connu.",
      'action_nothing': 'Rien',
      'action_resume': 'Reprendre',
      'action_playlist': 'Playlist',
      'action_favorites': 'Favoris',
      'action_dailyMix': 'Mix du jour',
      'action_downloads': 'Téléchargements',
      'kind_headphones': 'Casque',
      'kind_earbuds': 'Écouteurs',
      'kind_speaker': 'Enceinte',
      'kind_car': 'Voiture',
      'form_overEar': 'Casque',
      'form_inEar': 'Intra-auriculaires',
      'form_earbud': 'Écouteurs',
      'pickerTitle': 'Modèle',
      'searchHint': 'Rechercher un modèle',
      'noModel': 'Aucun modèle trouvé.',
      'noProfile': 'Aucun profil',
      'profileApplied': 'Profil appliqué.',
      'profileFailed': 'Profil indisponible. Vérifiez la connexion.',
      'profileMissing': 'Profil introuvable. Actualisez la liste.',
      'refreshList': 'Actualiser la liste',
      'listRefreshed': 'Liste à jour.',
      'listFailed': "La liste n'a pas pu être actualisée.",
      'credit':
          'Corrections du projet AutoEq de Jaakko Pasanen (licence MIT), '
          "d'après les mesures de leurs auteurs. Récupérées sur GitHub quand "
          'vous choisissez un modèle.',
      'needsAndroid9': 'Demande Android 9 ou plus récent.',
      'proposalTitle': 'Profil proposé',
      'apply': 'Appliquer',
      'chooseOther': 'Un autre modèle',
      'noThanks': 'Non merci',
      'profileChip': 'Profil : {model}',
      'proposedChip': 'Proposé : {model}',
      'chooseProfile': 'Profil du casque',
      'profileOnHint': "Corrige ce casque ; vos réglages s'y ajoutent.",
      'profileOffHint': 'Profil désactivé. Touchez pour le remettre.',
    },
  };
}
