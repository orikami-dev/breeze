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
import 'package:musify/ongaku/storage/storage_breakdown.dart' show formatBytes;

/// Breeze 2.3 « Découverte »: Sorties, Mix du jour, Mode voyage. Kept out
/// of upstream's ARB files; falls back to English.
class DecouverteStrings {
  const DecouverteStrings._(this.language, this._values);

  final String language;
  final Map<String, String> _values;

  static DecouverteStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static DecouverteStrings forLanguage(String code) => _all.containsKey(code)
      ? DecouverteStrings._(code, _all[code]!)
      : DecouverteStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  String size(int bytes) => formatBytes(bytes, language: language);

  // ------------------------------------------------------------ Sorties
  String get sorties => _t('sorties');
  String get sortiesShelf => _t('sortiesShelf');
  String get sortiesEmpty => _t('sortiesEmpty');
  String get sortiesEmptyHint => _t('sortiesEmptyHint');
  String get sortiesCheck => _t('sortiesCheck');
  String get sortiesChecking => _t('sortiesChecking');
  String get sortiesNone => _t('sortiesNone');
  String get sortiesOffline => _t('sortiesOffline');
  String get sortiesAllRead => _t('sortiesAllRead');
  String get sortiesNew => _t('sortiesNew');
  String sortiesFound(int n) => _t('sortiesFound').replaceAll('{n}', '$n');
  String newRelease(String title, String artist) => artist.isEmpty
      ? _t('newReleaseNoArtist').replaceAll('{title}', title)
      : _t('newRelease')
            .replaceAll('{title}', title)
            .replaceAll('{artist}', artist);
  String severalReleases(int n) =>
      _t('severalReleases').replaceAll('{n}', '$n');
  String get channelName => _t('channelName');
  String get channelDescription => _t('channelDescription');
  String get notifyTitle => _t('notifyTitle');
  String get notifyDescription => _t('notifyDescription');
  String get notifyDenied => _t('notifyDenied');
  List<String> get sortiesTerms => _t('sortiesTerms').split('|');

  // ------------------------------------------------------------ Mix du jour
  String get dailyMix => _t('dailyMix');
  String get dailyMixMaking => _t('dailyMixMaking');
  String get dailyMixNothing => _t('dailyMixNothing');
  String get dailyMixFromDownloads => _t('dailyMixFromDownloads');
  String get save => _t('save');
  String get download => _t('download');
  String get saved => _t('saved');
  String get saveFailed => _t('saveFailed');
  String get view => _t('view');
  String get retry => _t('retry');
  String downloading(int n) => _t('downloading').replaceAll('{n}', '$n');
  String get allDownloaded => _t('allDownloaded');
  String songs(int n) => _t(n == 1 ? 'song' : 'songs').replaceAll('{n}', '$n');

  /// « déc. », "Dec".
  String month(DateTime date) =>
      _t('months').split('|')[(date.month - 1).clamp(0, 11)];

  /// « 10 déc. », "Dec 10".
  String shortDate(DateTime date) =>
      _t('shortDate')
          .replaceAll('{d}', '${date.day}')
          .replaceAll('{m}', month(date));

  String dailyMixPlaylist(DateTime date) =>
      _t('dailyMixPlaylist').replaceAll('{date}', shortDate(date));

  // ------------------------------------------------------------ Mode voyage
  String get travel => _t('travel');
  String get travelDescription => _t('travelDescription');
  String get travelSpace => _t('travelSpace');
  String travelHours(double hours) => _t('travelHours').replaceAll(
    '{h}',
    hours >= 10
        ? hours.round().toString()
        : hours
              .toStringAsFixed(1)
              .replaceAll('.', language == 'fr' ? ',' : '.'),
  );
  String travelQuality(String quality) => _t('travelQuality_$quality');
  String get travelPreview => _t('travelPreview');
  String get groupLiked => _t('groupLiked');
  String get groupDailyMix => _t('groupDailyMix');
  String get groupHomeMixes => _t('groupHomeMixes');
  String get groupMostPlayed => _t('groupMostPlayed');
  String get groupPlaylists => _t('groupPlaylists');
  String travelTotal(int used, int budget) =>
      _t('travelTotal')
          .replaceAll('{used}', size(used))
          .replaceAll('{budget}', size(budget));
  String travelAlready(int n) => _t('travelAlready').replaceAll('{n}', '$n');
  String travelLeftOut(int n) => _t('travelLeftOut').replaceAll('{n}', '$n');
  String get travelAllowMobile => _t('travelAllowMobile');
  String get travelAllowMobileDescription => _t('travelAllowMobileDescription');
  String get travelWaitingWifi => _t('travelWaitingWifi');
  String travelProgress(int done, int total) =>
      _t('travelProgress')
          .replaceAll('{done}', '$done')
          .replaceAll('{total}', '$total');
  String get travelCancel => _t('travelCancel');
  String get travelCancelled => _t('travelCancelled');
  String get travelDone => _t('travelDone');
  String get travelNothing => _t('travelNothing');
  String get travelRemove => _t('travelRemove');
  String travelRemoveQuestion(int n) =>
      _t('travelRemoveQuestion').replaceAll('{n}', '$n');
  String travelRemoved(int n) => _t('travelRemoved').replaceAll('{n}', '$n');
  String travelCapLower(int cap) =>
      _t('travelCapLower').replaceAll('{cap}', size(cap));
  String get travelNoRoom => _t('travelNoRoom');
  String get travelOffline => _t('travelOffline');
  String get remove => _t('remove');
  String get cancel => _t('cancel');
  List<String> get travelTerms => _t('travelTerms').split('|');

  static const _all = <String, Map<String, String>>{
    'en': {
      'sorties': 'New releases',
      'sortiesShelf': 'New from artists you follow',
      'sortiesEmpty': 'No new releases yet.',
      'sortiesEmptyHint': 'Follow artists to see their releases here.',
      'sortiesCheck': 'Check now',
      'sortiesChecking': 'Checking…',
      'sortiesNone': 'Nothing new.',
      'sortiesOffline': 'A connection is needed.',
      'sortiesAllRead': 'Mark all as seen',
      'sortiesNew': 'New',
      'sortiesFound': '{n} new',
      'newRelease': 'New: {title} by {artist}',
      'newReleaseNoArtist': 'New: {title}',
      'severalReleases': '{n} new releases',
      'channelName': 'New releases',
      'channelDescription': 'New music from the artists you follow',
      'notifyTitle': 'Notify new releases',
      'notifyDescription': 'A notification when your artists release music.',
      'notifyDenied': 'Notifications are off for the app in Android settings.',
      'sortiesTerms': 'releases|new|notification|artists|follow',
      'dailyMix': 'Daily Mix',
      'dailyMixMaking': 'Making your mix…',
      'dailyMixNothing': 'Listen to a few songs to get your mix.',
      'dailyMixFromDownloads': 'Offline: made from your downloads.',
      'save': 'Save',
      'download': 'Download',
      'saved': 'Saved as a playlist',
      'saveFailed': 'Could not save the playlist',
      'view': 'View',
      'retry': 'Retry',
      'downloading': 'Downloading {n} songs',
      'allDownloaded': 'Already downloaded',
      'song': '{n} song',
      'songs': '{n} songs',
      'months': 'Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec',
      'shortDate': '{m} {d}',
      'dailyMixPlaylist': 'Daily Mix {date}',
      'travel': 'Travel mode',
      'travelDescription': 'Download music for a trip.',
      'travelSpace': 'Space to use',
      'travelHours': '≈ {h} h of music',
      'travelQuality_eco': 'Economy quality',
      'travelQuality_low': 'Low quality',
      'travelQuality_medium': 'Medium quality',
      'travelQuality_high': 'High quality',
      'travelPreview': 'What will be downloaded',
      'groupLiked': 'Favourite songs',
      'groupDailyMix': 'Daily Mix',
      'groupHomeMixes': 'Home mixes',
      'groupMostPlayed': 'Most played',
      'groupPlaylists': 'Playlists',
      'travelTotal': '{used} of {budget}',
      'travelAlready': '{n} already downloaded',
      'travelLeftOut': '{n} left out (no room)',
      'travelAllowMobile': 'Allow mobile data',
      'travelAllowMobileDescription': 'Otherwise Wi-Fi only.',
      'travelWaitingWifi': 'Waiting for Wi-Fi',
      'travelProgress': '{done} of {total}',
      'travelCancel': 'Stop',
      'travelCancelled': 'Stopped',
      'travelDone': 'Ready for the trip',
      'travelNothing': 'Nothing to download.',
      'travelRemove': 'Remove travel songs',
      'travelRemoveQuestion': 'Remove {n} songs downloaded for the trip? Favourites and songs kept since stay.',
      'travelRemoved': '{n} songs removed',
      'travelCapLower': 'Your download limit ({cap}) is lower.',
      'travelNoRoom': 'No room left under your download limit.',
      'travelOffline': 'A connection is needed.',
      'remove': 'Remove',
      'cancel': 'Cancel',
      'travelTerms': 'travel|trip|offline|download|plane',
    },
    'fr': {
      'sorties': 'Sorties',
      'sortiesShelf': 'Sorties de vos artistes',
      'sortiesEmpty': 'Aucune sortie pour le moment.',
      'sortiesEmptyHint': 'Suivez des artistes pour voir leurs sorties ici.',
      'sortiesCheck': 'Vérifier',
      'sortiesChecking': 'Vérification…',
      'sortiesNone': 'Rien de nouveau.',
      'sortiesOffline': 'Une connexion est nécessaire.',
      'sortiesAllRead': 'Tout marquer comme vu',
      'sortiesNew': 'Nouveau',
      'sortiesFound': '{n} nouveautés',
      'newRelease': 'Nouveau : {title} de {artist}',
      'newReleaseNoArtist': 'Nouveau : {title}',
      'severalReleases': '{n} nouvelles sorties',
      'channelName': 'Sorties',
      'channelDescription': 'Nouveaux titres des artistes que vous suivez',
      'notifyTitle': 'Notifier les sorties',
      'notifyDescription':
          'Une notification quand vos artistes sortent un titre.',
      'notifyDenied': "Les notifications sont coupées pour l'app dans les paramètres Android.",
      'sortiesTerms': 'sorties|nouveautés|notification|artistes|suivre',
      'dailyMix': 'Mix du jour',
      'dailyMixMaking': 'Préparation de votre mix…',
      'dailyMixNothing': 'Écoutez quelques titres pour avoir votre mix.',
      'dailyMixFromDownloads': 'Hors ligne : fait avec vos téléchargements.',
      'save': 'Enregistrer',
      'download': 'Télécharger',
      'saved': 'Enregistré en playlist',
      'saveFailed': "La playlist n'a pas pu être enregistrée",
      'view': 'Voir',
      'retry': 'Réessayer',
      'downloading': 'Téléchargement de {n} titres',
      'allDownloaded': 'Déjà téléchargé',
      'song': '{n} titre',
      'songs': '{n} titres',
      'months':
          'janv.|févr.|mars|avr.|mai|juin|juil.|août|sept.|oct.|nov.|déc.',
      'shortDate': '{d} {m}',
      'dailyMixPlaylist': 'Mix du jour {date}',
      'travel': 'Mode voyage',
      'travelDescription': 'Téléchargez de quoi écouter en voyage.',
      'travelSpace': 'Espace à utiliser',
      'travelHours': '≈ {h} h de musique',
      'travelQuality_eco': 'Qualité Économe',
      'travelQuality_low': 'Qualité basse',
      'travelQuality_medium': 'Qualité moyenne',
      'travelQuality_high': 'Qualité haute',
      'travelPreview': 'Ce qui sera téléchargé',
      'groupLiked': 'Titres favoris',
      'groupDailyMix': 'Mix du jour',
      'groupHomeMixes': "Mixes de l'accueil",
      'groupMostPlayed': 'Les plus écoutés',
      'groupPlaylists': 'Playlists',
      'travelTotal': '{used} sur {budget}',
      'travelAlready': '{n} déjà téléchargés',
      'travelLeftOut': '{n} laissés de côté (pas de place)',
      'travelAllowMobile': 'Autoriser les données mobiles',
      'travelAllowMobileDescription': 'Sinon, en Wi-Fi seulement.',
      'travelWaitingWifi': 'En attente du Wi-Fi',
      'travelProgress': '{done} sur {total}',
      'travelCancel': 'Arrêter',
      'travelCancelled': 'Arrêté',
      'travelDone': 'Prêt pour le voyage',
      'travelNothing': 'Rien à télécharger.',
      'travelRemove': 'Retirer les titres du voyage',
      'travelRemoveQuestion': 'Retirer {n} titres téléchargés pour le voyage ? Les favoris et ceux gardés depuis restent.',
      'travelRemoved': '{n} titres retirés',
      'travelCapLower':
          'Votre limite des téléchargements ({cap}) est plus basse.',
      'travelNoRoom': 'Plus de place sous votre limite des téléchargements.',
      'travelOffline': 'Une connexion est nécessaire.',
      'remove': 'Retirer',
      'cancel': 'Annuler',
      'travelTerms': 'voyage|vacances|hors ligne|télécharger|avion',
    },
  };
}
