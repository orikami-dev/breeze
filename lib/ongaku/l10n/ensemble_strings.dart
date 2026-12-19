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
import 'package:musify/ongaku/ensemble/session_state.dart';

/// Strings of « Ensemble » (Breeze 3.0): listening together, Party Mode,
/// shared playlists, and the little web page friends open (`web_` keys).
/// Kept out of upstream's ARB files; falls back to English.
class EnsembleStrings {
  const EnsembleStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static EnsembleStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static EnsembleStrings forLanguage(String code) => _all.containsKey(code)
      ? EnsembleStrings._(code, _all[code]!)
      : EnsembleStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// The web page's texts, for its JSON settings.
  Map<String, String> get web => {
    for (final key in _all['en']!.keys)
      if (key.startsWith('web_')) key.substring(4): _t(key),
  };

  String get title => _t('title');
  String get listenTogether => _t('listenTogether');
  String get intro => _t('intro');
  String get host => _t('host');
  String get nearby => _t('nearby');
  String get searching => _t('searching');
  String get noneNearby => _t('noneNearby');
  String get refresh => _t('refresh');
  String get join => _t('join');
  String get noWifi => _t('noWifi');
  String get hosting => _t('hosting');
  String get scan => _t('scan');
  String get end => _t('end');
  String get leave => _t('leave');
  String get guests => _t('guests');
  String get noGuests => _t('noGuests');
  String get remove => _t('remove');
  String get askBody => _t('askBody');
  String get accept => _t('accept');
  String get refuse => _t('refuse');
  String get guestControl => _t('guestControl');
  String get guestControlInfo => _t('guestControlInfo');
  String get connecting => _t('connecting');
  String get waiting => _t('waiting');
  String get syncing => _t('syncing');
  String get live => _t('live');
  String get reconnecting => _t('reconnecting');
  String get unplayable => _t('unplayable');
  String get unplayableInfo => _t('unplayableInfo');
  String get notRecorded => _t('notRecorded');
  String get nothingPlays => _t('nothingPlays');
  String get party => _t('party');
  String get partyInfo => _t('partyInfo');
  String get partyEmpty => _t('partyEmpty');
  String get pauseAdds => _t('pauseAdds');
  String get perGuest => _t('perGuest');
  String get unlimited => _t('unlimited');
  String get playing => _t('playing');
  String get newCode => _t('newCode');
  String get newCodeInfo => _t('newCodeInfo');
  String get copyLink => _t('copyLink');
  String get copied => _t('copied');
  String get collab => _t('collab');
  String get collabLive => _t('collabLive');
  String get collabOffline => _t('collabOffline');
  String get collabMake => _t('collabMake');
  String get collabPick => _t('collabPick');
  String get collabNoPlaylists => _t('collabNoPlaylists');
  String get collabStop => _t('collabStop');
  String get collabSend => _t('collabSend');
  String get collabAddCurrent => _t('collabAddCurrent');
  String get settingsDesc => _t('settingsDesc');
  String get yourName => _t('yourName');
  String get yourNameInfo => _t('yourNameInfo');
  String get save => _t('save');
  String get cancel => _t('cancel');
  String get permissionTitle => _t('permissionTitle');
  String get heldHere => _t('heldHere');
  String get resume => _t('resume');
  String get latency => _t('latency');
  String get latencyInfo => _t('latencyInfo');
  String get startFailed => _t('startFailed');
  String get options => _t('options');
  String get back => _t('back');
  String get requests => _t('requests');
  String get linkError => _t('linkError');
  String get alreadyIn => _t('alreadyIn');
  String get add => _t('add');
  String get joinAskAnon => _t('joinAskAnon');
  String get playlistMerge => _t('playlistMerge');
  String get trustedWifi => _t('trustedWifi');

  String guestCount(int n) =>
      n == 1 ? _t('guestsOne') : _t('guestsMany').replaceAll('{n}', '$n');
  String songCount(int n) =>
      n == 1 ? _t('songsOne') : _t('songsMany').replaceAll('{n}', '$n');
  String askTitle(String name) => _t('askTitle').replaceAll('{name}', name);
  String withHost(String name) => _t('with').replaceAll('{name}', name);
  String addedBy(String name) => _t('addedBy').replaceAll('{name}', name);
  String collabAdded(String title) =>
      _t('collabAdded').replaceAll('{title}', title);
  String collabMerged(String title, int n) =>
      (n == 0
              ? _t('collabNothing')
              : n == 1
              ? _t('collabMergedOne')
              : _t('collabMerged'))
          .replaceAll('{title}', title)
          .replaceAll('{n}', '$n');
  String collabImported(String title) =>
      _t('collabImported').replaceAll('{title}', title);
  String ending(GuestEnding why) => _t('end_${why.name}');
  String joinAsk(String name) => _t('joinAsk').replaceAll('{name}', name);
  String joinAskBody(String address) =>
      _t('joinAskBody').replaceAll('{address}', address);
  String playlistAsk(String title) =>
      _t('playlistAsk').replaceAll('{title}', title);
  List<String> get terms => _t('terms').split(',');
  String gap(int n) => _t('gap').replaceAll('{n}', '$n');

  static const Map<String, Map<String, String>> _all = {
    'en': {
      'title': 'Ensemble',
      'listenTogether': 'Listen Together',
      'intro': 'The same song at the same moment, on phones sharing a Wi-Fi.',
      'host': 'Start a Session',
      'nearby': 'Nearby',
      'searching': 'Looking…',
      'noneNearby': 'No session on this Wi-Fi.',
      'refresh': 'Refresh',
      'join': 'Join',
      'guestsOne': '1 guest',
      'guestsMany': '{n} guests',
      'noWifi': 'Connect to a Wi-Fi network first.',
      'hosting': 'Your Session',
      'scan': 'Friends scan this with their camera.',
      'end': 'End Session',
      'leave': 'Leave',
      'guests': 'Guests',
      'noGuests': 'Nobody yet.',
      'remove': 'Remove',
      'askTitle': '{name} wants to listen with you',
      'askBody': 'This phone will play your queue in sync.',
      'accept': 'Accept',
      'refuse': 'Decline',
      'guestControl': 'Guests Control Playback',
      'guestControlInfo': 'Play, pause, seek and skip.',
      'connecting': 'Connecting…',
      'waiting': 'Waiting for the host…',
      'syncing': 'Syncing…',
      'live': 'In sync',
      'reconnecting': 'Connection lost, trying again…',
      'end_left': 'You left the session.',
      'end_hostEnded': 'The host ended the session.',
      'end_refused': 'The host declined.',
      'end_removed': 'The host removed you.',
      'end_full': 'The session is full.',
      'end_unreachable': 'Host not reachable on this Wi-Fi.',
      'end_lost': 'Connection lost.',
      'end_version': 'Update Breeze on both phones to listen together.',
      'end_code': 'This QR code no longer works. Scan the new one.',
      'with': 'With {name}',
      'unplayable': 'This song cannot play here.',
      'unplayableInfo':
          'It is a file or a server of the host. Back at the next song.',
      'notRecorded': 'What you hear in a session stays out of your history and statistics.',
      'nothingPlays': 'Nothing plays yet.',
      'party': 'Party Mode',
      'partyInfo': 'Friends add songs from their browser, no app needed.',
      'partyEmpty': 'No songs added yet.',
      'pauseAdds': 'Pause Adds',
      'perGuest': 'Adds per Person',
      'unlimited': 'No limit',
      'addedBy': 'Added by {name}',
      'playing': 'Playing',
      'newCode': 'New Code',
      'newCodeInfo': 'The old QR code stops working.',
      'copyLink': 'Copy Link',
      'copied': 'Link copied',
      'collab': 'Shared Playlists',
      'collabLive': 'On this Wi-Fi, guests add songs live.',
      'collabOffline': 'Elsewhere, share the link: songs your friends add come back merged, without duplicates. Removals stay on each phone.',
      'collabMake': 'Share a Playlist',
      'collabPick': 'Choose a Playlist',
      'collabNoPlaylists': 'Create a playlist first.',
      'collabStop': 'Stop Sharing',
      'collabSend': 'Send Link',
      'collabAddCurrent': 'Add Current Song',
      'collabAdded': 'Added to « {title} »',
      'collabMerged': '« {title} »: {n} songs added',
      'collabMergedOne': '« {title} »: 1 song added',
      'collabNothing': '« {title} »: nothing new',
      'collabImported': '« {title} » added, shared',
      'songsOne': '1 song',
      'songsMany': '{n} songs',
      'settingsDesc': 'Sessions, guests and Party Mode.',
      'yourName': 'Your Name',
      'yourNameInfo': 'Shown to the other phones.',
      'save': 'Save',
      'cancel': 'Cancel',
      'permissionTitle': 'Nearby devices',
      'terms': 'together,session,party,group,friends,sync,qr',
      'web_title': '{host}\'s party',
      'web_now': 'Now Playing',
      'web_next': 'Party queue',
      'web_search': 'Add a song',
      'web_hint': 'Song or artist',
      'web_go': 'Search',
      'web_add': 'Add',
      'web_added': 'Added',
      'web_paused': 'Adds are paused.',
      'web_limit': 'Limit reached: wait for one of your songs to play.',
      'web_duplicate': 'Already in the queue.',
      'web_left': '{n} adds left',
      'web_leftOne': '1 add left',
      'web_name': 'Your name (optional)',
      'web_app': 'Have Breeze? Listen on your phone',
      'web_ended': 'The party is over.',
      'web_error': 'Something went wrong. Try again.',
      'web_slow': 'Too fast. Wait a moment.',
      'web_noResults': 'No results.',
      'web_nothing': 'Nothing yet.',
      'web_by': 'by {name}',
      'heldHere': 'Paused on this phone',
      'resume': 'Resume',
      'latency': 'Sound Delay',
      'latencyInfo': 'For Bluetooth earbuds or speakers.',
      'startFailed': 'The session could not start.',
      'options': 'Options',
      'back': 'Back',
      'requests': 'Waiting',
      'linkError': 'This link cannot be opened.',
      'alreadyIn': 'Leave the current session first.',
      'add': 'Add',
      'joinAsk': 'Join {name}\'s session?',
      'joinAskAnon': 'Join this session?',
      'joinAskBody': 'A phone on your local network ({address}). You will hear what it plays.',
      'playlistAsk': 'Add the playlist « {title} »?',
      'playlistMerge': 'Merged into your shared playlist.',
      'trustedWifi': 'Use on a Wi-Fi you trust.',
      'gap': 'Gap {n} ms',
    },
    'fr': {
      'title': 'Ensemble',
      'listenTogether': 'Écouter ensemble',
      'intro':
          'Le même titre au même moment, sur les téléphones du même Wi-Fi.',
      'host': 'Lancer une session',
      'nearby': 'À proximité',
      'searching': 'Recherche…',
      'noneNearby': 'Aucune session sur ce Wi-Fi.',
      'refresh': 'Actualiser',
      'join': 'Rejoindre',
      'guestsOne': '1 invité',
      'guestsMany': '{n} invités',
      'noWifi': 'Connectez-vous d\'abord à un Wi-Fi.',
      'hosting': 'Votre session',
      'scan': 'Vos amis le scannent avec l\'appareil photo.',
      'end': 'Terminer la session',
      'leave': 'Quitter',
      'guests': 'Invités',
      'noGuests': 'Personne pour l\'instant.',
      'remove': 'Retirer',
      'askTitle': '{name} veut écouter avec vous',
      'askBody': 'Ce téléphone jouera votre file, en même temps.',
      'accept': 'Accepter',
      'refuse': 'Refuser',
      'guestControl': 'Les invités pilotent',
      'guestControlInfo': 'Lecture, pause, avance et titre suivant.',
      'connecting': 'Connexion…',
      'waiting': 'En attente de l\'hôte…',
      'syncing': 'Synchronisation…',
      'live': 'Synchronisé',
      'reconnecting': 'Connexion perdue, nouvel essai…',
      'end_left': 'Vous avez quitté la session.',
      'end_hostEnded': 'L\'hôte a terminé la session.',
      'end_refused': 'L\'hôte a refusé.',
      'end_removed': 'L\'hôte vous a retiré.',
      'end_full': 'La session est complète.',
      'end_unreachable': 'Hôte injoignable sur ce Wi-Fi.',
      'end_lost': 'Connexion perdue.',
      'end_version':
          'Mettez Breeze à jour sur les deux téléphones pour écouter ensemble.',
      'end_code': 'Ce code QR ne marche plus. Scannez le nouveau.',
      'with': 'Avec {name}',
      'unplayable': 'Ce titre ne peut pas être lu ici.',
      'unplayableInfo': 'C\'est un fichier ou un serveur de l\'hôte. Reprise au titre suivant.',
      'notRecorded': 'Ce que vous écoutez en session reste hors de votre historique et de vos statistiques.',
      'nothingPlays': 'Rien ne joue pour l\'instant.',
      'party': 'Mode soirée',
      'partyInfo':
          'Vos amis ajoutent des titres depuis leur navigateur, sans app.',
      'partyEmpty': 'Aucun titre ajouté.',
      'pauseAdds': 'Suspendre les ajouts',
      'perGuest': 'Ajouts par personne',
      'unlimited': 'Sans limite',
      'addedBy': 'Ajouté par {name}',
      'playing': 'En cours',
      'newCode': 'Nouveau code',
      'newCodeInfo': 'L\'ancien code QR ne marche plus.',
      'copyLink': 'Copier le lien',
      'copied': 'Lien copié',
      'collab': 'Playlists partagées',
      'collabLive': 'Sur ce Wi-Fi, les invités ajoutent des titres en direct.',
      'collabOffline': 'Ailleurs, partagez le lien : les titres ajoutés par vos amis reviennent fusionnés, sans doublons. Les suppressions restent sur chaque téléphone.',
      'collabMake': 'Partager une playlist',
      'collabPick': 'Choisir une playlist',
      'collabNoPlaylists': 'Créez d\'abord une playlist.',
      'collabStop': 'Ne plus partager',
      'collabSend': 'Envoyer le lien',
      'collabAddCurrent': 'Ajouter le titre en cours',
      'collabAdded': 'Ajouté à « {title} »',
      'collabMerged': '« {title} » : {n} titres ajoutés',
      'collabMergedOne': '« {title} » : 1 titre ajouté',
      'collabNothing': '« {title} » : rien de nouveau',
      'collabImported': '« {title} » ajoutée, partagée',
      'songsOne': '1 titre',
      'songsMany': '{n} titres',
      'settingsDesc': 'Sessions, invités et mode soirée.',
      'yourName': 'Votre nom',
      'yourNameInfo': 'Affiché aux autres téléphones.',
      'save': 'Enregistrer',
      'cancel': 'Annuler',
      'permissionTitle': 'Appareils à proximité',
      'terms': 'ensemble,session,soirée,fête,amis,groupe,synchro,qr',
      'web_title': 'La soirée de {host}',
      'web_now': 'En cours',
      'web_next': 'File de la soirée',
      'web_search': 'Ajouter un titre',
      'web_hint': 'Titre ou artiste',
      'web_go': 'Rechercher',
      'web_add': 'Ajouter',
      'web_added': 'Ajouté',
      'web_paused': 'Les ajouts sont suspendus.',
      'web_limit': 'Limite atteinte : attendez qu\'un de vos titres passe.',
      'web_duplicate': 'Déjà dans la file.',
      'web_left': 'Encore {n} ajouts',
      'web_leftOne': 'Encore 1 ajout',
      'web_name': 'Votre prénom (facultatif)',
      'web_app': 'Vous avez Breeze ? Écoutez sur votre téléphone',
      'web_ended': 'La soirée est terminée.',
      'web_error': 'Un souci. Réessayez.',
      'web_slow': 'Trop vite. Patientez un instant.',
      'web_noResults': 'Aucun résultat.',
      'web_nothing': 'Rien pour l\'instant.',
      'web_by': 'par {name}',
      'heldHere': 'En pause sur ce téléphone',
      'resume': 'Reprendre',
      'latency': 'Décalage du son',
      'latencyInfo': 'Pour des écouteurs ou une enceinte Bluetooth.',
      'startFailed': 'La session n\'a pas pu démarrer.',
      'options': 'Options',
      'back': 'Retour',
      'requests': 'En attente',
      'linkError': 'Ce lien ne peut pas être ouvert.',
      'alreadyIn': 'Quittez d\'abord la session en cours.',
      'add': 'Ajouter',
      'joinAsk': 'Rejoindre l\'écoute de {name} ?',
      'joinAskAnon': 'Rejoindre cette écoute ?',
      'joinAskBody': 'Un téléphone de votre réseau local ({address}). Vous écouterez ce qu\'il joue.',
      'playlistAsk': 'Ajouter la playlist « {title} » ?',
      'playlistMerge': 'Fusion avec votre playlist partagée.',
      'trustedWifi': 'À utiliser sur un Wi-Fi de confiance.',
      'gap': 'Écart {n} ms',
    },
  };
}
