/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/brand.dart';

/// Strings of the library, the year recap and the backup (Ondéa 2.0).
/// Kept out of upstream's ARB files, like `OngakuStrings`. Falls back to
/// English for languages not listed here.
class BibliothequeStrings {
  const BibliothequeStrings._(this._lang, this._values);

  final String _lang;
  final Map<String, String> _values;

  static BibliothequeStrings of(BuildContext context) =>
      forLanguage(Localizations.maybeLocaleOf(context)?.languageCode ?? 'en');

  static BibliothequeStrings forLanguage(String code) => _all.containsKey(code)
      ? BibliothequeStrings._(code, _all[code]!)
      : BibliothequeStrings._('en', _all['en']!);

  String _t(String key) => _values[key] ?? _all['en']![key]!;

  /// One or many, with {n}: French uses the singular for 0 and 1.
  String _n(String key, int n) {
    final one = _lang == 'fr' ? n < 2 : n == 1;
    return _t('$key${one ? 'One' : 'Many'}').replaceAll('{n}', '$n');
  }

  // Library.
  String get filters => _t('filters');
  String get filterDownloaded => _t('filterDownloaded');
  String get filterOnDevice => _t('filterOnDevice');
  String get filterLiked => _t('filterLiked');
  String get layoutGrid => _t('layoutGrid');
  String get layoutList => _t('layoutList');
  String get newPlaylist => _t('newPlaylist');
  String get newFolder => _t('newFolder');
  String get folders => _t('folders');
  String get myPlaylists => _t('myPlaylists');
  String get addedPlaylists => _t('addedPlaylists');
  String get likedPlaylists => _t('likedPlaylists');
  String get downloadedPlaylists => _t('downloadedPlaylists');
  String get collections => _t('collections');
  String get songs => _t('songs');
  String get folderName => _t('folderName');
  String get renameFolder => _t('renameFolder');
  String get deleteFolder => _t('deleteFolder');
  String get deleteFolderBody => _t('deleteFolderBody');
  String get folderEmpty => _t('folderEmpty');
  String get folderEmptyBody => _t('folderEmptyBody');
  String get addPlaylists => _t('addPlaylists');
  String get moveToFolder => _t('moveToFolder');
  String get removeFromFolder => _t('removeFromFolder');
  String movedTo(String name) => _t('movedTo').replaceAll('{name}', name);
  String get create => _t('create');
  String get rename => _t('rename');
  String get cancel => _t('cancel');
  String get delete => _t('delete');
  String get pin => _t('pin');
  String get unpin => _t('unpin');
  String get deletePlaylist => _t('deletePlaylist');
  String get deletePlaylistBody => _t('deletePlaylistBody');
  String playlistCount(int n) => _n('playlistCount', n);
  String songCount(int n) => _n('songCount', n);
  String get noPlaylists => _t('noPlaylists');
  String get noPlaylistsBody => _t('noPlaylistsBody');
  String get filterEmptyDownloaded => _t('filterEmptyDownloaded');
  String get filterEmptyOnDevice => _t('filterEmptyOnDevice');
  String get filterEmptyLiked => _t('filterEmptyLiked');
  String get openLocalFiles => _t('openLocalFiles');
  String get moreActions => _t('moreActions');
  String get inFolder => _t('inFolder');
  String get noOtherFolder => _t('noOtherFolder');

  // Selection.
  String selectedCount(int n) => n == 0 ? _t('selectNone') : _n('selected', n);
  String get selectHint => _t('selectHint');
  String get selectAll => _t('selectAll');
  String get deselectAll => _t('deselectAll');
  String get exitSelection => _t('exitSelection');
  String get actAddToPlaylist => _t('actAddToPlaylist');
  String get actPlayNext => _t('actPlayNext');
  String get actAddToQueue => _t('actAddToQueue');
  String get actDownload => _t('actDownload');
  String get actRemoveDownload => _t('actRemoveDownload');
  String get actRemoveFromPlaylist => _t('actRemoveFromPlaylist');
  String get actRemoveFromLiked => _t('actRemoveFromLiked');
  String get actRemoveFromHistory => _t('actRemoveFromHistory');
  String removeFromPlaylistQuestion(int n) => _n('removeFromPlaylistQ', n);
  String removeFromLikedQuestion(int n) => _n('removeFromLikedQ', n);
  String removeFromHistoryQuestion(int n) => _n('removeFromHistoryQ', n);
  String removeDownloadsQuestion(int n) => _n('removeDownloadsQ', n);
  String queued(int n) => _n('queued', n);
  String playingNext(int n) => _n('playingNext', n);
  String downloading(int n) => _n('downloading', n);
  String downloaded(int n) => _n('downloaded', n);
  String downloadFailed(int n) => _n('downloadFailed', n);
  String get nothingToDownload => _t('nothingToDownload');
  String removed(int n) => _n('removed', n);
  String downloadsRemoved(int n) => _n('downloadsRemoved', n);

  // Year recap.
  String recapTitle(int year) => _t('recapTitle').replaceAll('{year}', '$year');
  String recapBannerTitle(int year) =>
      _t('recapBannerTitle').replaceAll('{year}', '$year');
  String get recapBannerBody => _t('recapBannerBody');
  String get recapBannerCta => _t('recapBannerCta');
  String get recapSoFar => _t('recapSoFar');
  String get recapIntroBody =>
      _t('recapIntroBody').replaceAll('{app}', appName);
  String get recapMinutesTitle => _t('recapMinutesTitle');
  String recapMinutesHours(int hours) =>
      hours < 1 ? _t('recapMinutesStart') : _n('recapMinutesHours', hours);
  String recapMinutesDays(int days) => _n('recapMinutesDays', days);
  String recapBestMonth(String month) =>
      _t('recapBestMonth').replaceAll('{month}', month);
  String get recapTopSongTitle => _t('recapTopSongTitle');
  String recapPlayedTimes(int n) => _n('recapPlayed', n);
  String get recapTopSongsTitle => _t('recapTopSongsTitle');
  String get recapTopArtistsTitle => _t('recapTopArtistsTitle');
  String get recapMomentTitle => _t('recapMomentTitle');
  String recapMoment(String day, String hour) =>
      _t('recapMoment').replaceAll('{day}', day).replaceAll('{hour}', hour);
  String recapPartOfDay(String part) => _t('recapPart_$part');
  String get recapMomentNote => _t('recapMomentNote');
  String get recapDiscoveriesTitle => _t('recapDiscoveriesTitle');
  String recapDistinctSongs(int n) => _n('recapDistinctSongs', n);
  String recapDistinctArtists(int n) => _n('recapDistinctArtists', n);
  String get recapGenreTitle => _t('recapGenreTitle');
  String get recapOutroTitle => _t('recapOutroTitle');
  String get recapOutroThin => _t('recapOutroThin');
  String get recapNotEnoughTitle => _t('recapNotEnoughTitle');
  String recapNotEnoughBody(int year) =>
      _t('recapNotEnoughBody').replaceAll('{year}', '$year');
  String get recapStatsOff => _t('recapStatsOff');
  String get recapShare => _t('recapShare');
  String recapShareText(int year) =>
      _t('recapShareText')
          .replaceAll('{year}', '$year')
          .replaceAll('{app}', appName);
  String get recapClose => _t('recapClose');
  String get recapNext => _t('recapNext');
  String get recapPrevious => _t('recapPrevious');
  String get recapStatMinutes => _t('recapStatMinutes');
  String get recapStatSongs => _t('recapStatSongs');
  String get recapStatArtists => _t('recapStatArtists');
  String get recapStatTopSong => _t('recapStatTopSong');
  String get recapYouRow => _t('recapYouRow');
  String recapYouRowBody(int year) =>
      _t('recapYouRowBody').replaceAll('{year}', '$year');
  String recapMinutes(int n) => _n('recapMinutes', n);
  String get recapShareFailed => _t('recapShareFailed');

  // Backup.
  String get backupTitle => _t('backupTitle');
  String get backupEntry => _t('backupEntry');
  String get backupEntryNever => _t('backupEntryNever');
  String backupEntryLast(String date) =>
      _t('backupEntryLast').replaceAll('{date}', date);
  String get backupIntro => _t('backupIntro');
  String get backupNotIncluded => _t('backupNotIncluded');
  String get backupExport => _t('backupExport');
  String get backupShare => _t('backupShare');
  String get backupImport => _t('backupImport');
  String get backupImportBody => _t('backupImportBody');
  String get backupLast => _t('backupLast');
  String get backupNever => _t('backupNever');
  String get backupOld => _t('backupOld');
  String get backupSaved => _t('backupSaved');
  String get backupCancelled => _t('backupCancelled');
  String get backupFailed => _t('backupFailed');
  String get restoreConfirmTitle => _t('restoreConfirmTitle');
  String restoreConfirmBody(String date) =>
      _t('restoreConfirmBody').replaceAll('{date}', date);
  String get restoreConfirmBodyUndated => _t('restoreConfirmBodyUndated');
  String get restoreReplace => _t('restoreReplace');
  String get restoreDone => _t('restoreDone');
  String get restoreInvalid => _t('restoreInvalid');
  String get restoreFailed => _t('restoreFailed');
  String get restoreUndo => _t('restoreUndo');
  String restoreUndoBody(String date) =>
      _t('restoreUndoBody').replaceAll('{date}', date);
  String get backupContents => _t('backupContents');
  String summaryPlaylists(int n) => _n('summaryPlaylists', n);
  String summaryFolders(int n) => _n('summaryFolders', n);
  String summaryLiked(int n) => _n('summaryLiked', n);
  String summaryLocal(int n) => _n('summaryLocal', n);
  String get summaryStats => _t('summaryStats');
  String get summarySettings => _t('summarySettings');
  String get backupLegacy => _t('backupLegacy');
  String get yourLibrary => _t('yourLibrary');
  String get restoreSection => _t('restoreSection');
  String get working => _t('working');
  String get restoreNewer => _t('restoreNewer');
  String get undoConfirmTitle => _t('undoConfirmTitle');
  String get undoConfirmBody => _t('undoConfirmBody');
  String get undo => _t('undo');

  String get ongakuSection => _t('ongakuSection');
  String get ongakuSteps => _t('ongakuSteps');
  String get ongakuOpen => _t('ongakuOpen');
  String get ongakuChoose => _t('ongakuChoose');
  String get ongakuChooseBody => _t('ongakuChooseBody');
  String get ongakuEntry => _t('ongakuEntry');
  String get ongakuEntryBody => _t('ongakuEntryBody');
  String get ongakuWelcomeTitle => _t('ongakuWelcomeTitle');
  String get ongakuWelcomeBody => _t('ongakuWelcomeBody');
  String get ongakuWelcomeImport => _t('ongakuWelcomeImport');
  String get ongakuWelcomeLater => _t('ongakuWelcomeLater');
  String get ongakuNotOpened => _t('ongakuNotOpened');

  static const _all = <String, Map<String, String>>{
    'en': {
      'filters': 'Filters',
      'filterDownloaded': 'Downloaded',
      'filterOnDevice': 'On this phone',
      'filterLiked': 'Liked',
      'layoutGrid': 'Show as grid',
      'layoutList': 'Show as list',
      'newPlaylist': 'New Playlist',
      'newFolder': 'New Folder',
      'folders': 'Folders',
      'myPlaylists': 'My Playlists',
      'addedPlaylists': 'Added Playlists',
      'likedPlaylists': 'Liked Playlists',
      'downloadedPlaylists': 'Downloaded Playlists',
      'collections': 'Playlists and Albums',
      'songs': 'Songs',
      'folderName': 'Folder name',
      'renameFolder': 'Rename Folder',
      'deleteFolder': 'Delete Folder',
      'deleteFolderBody': 'Its playlists go back to your library.',
      'folderEmpty': 'This folder is empty',
      'folderEmptyBody':
          'Add playlists from your library, or move one here from its menu.',
      'addPlaylists': 'Add Playlists',
      'moveToFolder': 'Move to a Folder',
      'removeFromFolder': 'Remove from Folder',
      'movedTo': 'Moved to {name}',
      'create': 'Create',
      'rename': 'Rename',
      'cancel': 'Cancel',
      'delete': 'Delete',
      'pin': 'Pin to Library',
      'unpin': 'Unpin',
      'deletePlaylist': 'Delete Playlist',
      'deletePlaylistBody': 'This playlist will be removed from your library.',
      'playlistCountOne': '{n} playlist',
      'playlistCountMany': '{n} playlists',
      'songCountOne': '{n} song',
      'songCountMany': '{n} songs',
      'noPlaylists': 'No playlists yet',
      'noPlaylistsBody': 'Create a playlist, or a folder to sort them.',
      'filterEmptyDownloaded':
          'Nothing downloaded yet. Download a song or a playlist to listen '
          'without a connection.',
      'filterEmptyOnDevice':
          'No music from this phone yet. Add files or a folder in Local '
          'Files.',
      'filterEmptyLiked': 'Songs and playlists you like will show here.',
      'openLocalFiles': 'Open Local Files',
      'moreActions': 'More actions',
      'inFolder': 'In this folder',
      'noOtherFolder': 'No other folder yet.',
      'selectNone': 'Select songs',
      'selectedOne': '{n} selected',
      'selectedMany': '{n} selected',
      'selectHint': 'Select',
      'selectAll': 'Select All',
      'deselectAll': 'Deselect All',
      'exitSelection': 'Cancel selection',
      'actAddToPlaylist': 'Add to Playlist',
      'actPlayNext': 'Play Next',
      'actAddToQueue': 'Add to Queue',
      'actDownload': 'Download',
      'actRemoveDownload': 'Remove Download',
      'actRemoveFromPlaylist': 'Remove from Playlist',
      'actRemoveFromLiked': 'Remove from Liked',
      'actRemoveFromHistory': 'Remove from History',
      'removeFromPlaylistQOne': 'Remove this song from the playlist?',
      'removeFromPlaylistQMany': 'Remove {n} songs from the playlist?',
      'removeFromLikedQOne': 'Remove this song from your liked songs?',
      'removeFromLikedQMany': 'Remove {n} songs from your liked songs?',
      'removeFromHistoryQOne': 'Remove this song from your history?',
      'removeFromHistoryQMany': 'Remove {n} songs from your history?',
      'removeDownloadsQOne':
          'Delete the download of this song? It stays in your library.',
      'removeDownloadsQMany':
          'Delete the download of {n} songs? They stay in your library.',
      'queuedOne': '1 song added to the queue',
      'queuedMany': '{n} songs added to the queue',
      'playingNextOne': '1 song will play next',
      'playingNextMany': '{n} songs will play next',
      'downloadingOne': 'Downloading 1 song…',
      'downloadingMany': 'Downloading {n} songs…',
      'downloadedOne': '1 song downloaded',
      'downloadedMany': '{n} songs downloaded',
      'downloadFailedOne': '1 song could not be downloaded',
      'downloadFailedMany': '{n} songs could not be downloaded',
      'nothingToDownload': 'These songs are already on this phone',
      'removedOne': '1 song removed',
      'removedMany': '{n} songs removed',
      'downloadsRemovedOne': '1 download deleted',
      'downloadsRemovedMany': '{n} downloads deleted',
      'recapTitle': 'Your {year} in Music',
      'recapBannerTitle': 'Your {year}',
      'recapBannerBody': 'Your minutes, songs and artists of the year.',
      'recapBannerCta': 'Open',
      'recapSoFar': 'Since 1 January',
      'recapIntroBody': 'Here is what you listened to on {app}.',
      'recapMinutesTitle': 'Minutes listened',
      'recapMinutesStart': 'A fine start.',
      'recapMinutesHoursOne': "That's an hour of music.",
      'recapMinutesHoursMany': "That's {n} hours of music.",
      'recapMinutesDaysOne': "That's more than a whole day of music.",
      'recapMinutesDaysMany': "That's more than {n} days of music.",
      'recapBestMonth': 'Your top month: {month}',
      'recapTopSongTitle': 'Your #1 Song',
      'recapPlayedOne': 'Played once',
      'recapPlayedMany': 'Played {n} times',
      'recapTopSongsTitle': 'Your Top Songs',
      'recapTopArtistsTitle': 'Your Top Artists',
      'recapMomentTitle': 'Your Music Moment',
      'recapMoment': '{day}, around {hour}',
      'recapPart_morning': 'You listen most in the morning.',
      'recapPart_afternoon': 'You listen most in the afternoon.',
      'recapPart_evening': 'You listen most in the evening.',
      'recapPart_night': 'You listen most at night.',
      'recapMomentNote': 'Estimated from your listening.',
      'recapDiscoveriesTitle': 'Your Discoveries',
      'recapDistinctSongsOne': '{n} song',
      'recapDistinctSongsMany': '{n} different songs',
      'recapDistinctArtistsOne': 'by a single artist',
      'recapDistinctArtistsMany': 'by {n} artists',
      'recapGenreTitle': 'Your Genre of the Year',
      'recapOutroTitle': 'Thanks for this year in music',
      'recapOutroThin':
          'Keep listening: your recap fills up as the weeks go by.',
      'recapNotEnoughTitle': 'Not enough listening yet',
      'recapNotEnoughBody':
          'Play a few songs and come back: your {year} recap fills up as '
          'you listen.',
      'recapStatsOff':
          'Listening statistics are off. Turn them on in Listening '
          'Statistics to get your recap.',
      'recapShare': 'Share',
      'recapShareText': 'My {year} in music on {app}',
      'recapClose': 'Close',
      'recapNext': 'Next',
      'recapPrevious': 'Previous',
      'recapStatMinutes': 'minutes',
      'recapStatSongs': 'songs',
      'recapStatArtists': 'artists',
      'recapStatTopSong': '#1',
      'recapYouRow': 'Your Year in Music',
      'recapYouRowBody': 'Your {year} recap, card by card',
      'recapMinutesOne': '{n} min',
      'recapMinutesMany': '{n} min',
      'recapShareFailed': 'The image could not be shared.',
      'backupTitle': 'Backup',
      'backupEntry': 'Backup and Restore',
      'backupEntryNever': 'Never backed up',
      'backupEntryLast': 'Last backup: {date}',
      'backupIntro':
          'Save your whole library in one file: playlists and folders, liked '
          'songs, history, listening statistics, the list of local files, '
          'theme, calibrated sound and settings.',
      'backupNotIncluded':
          'Downloaded songs and the audio files themselves are not included.',
      'backupExport': 'Export Library',
      'backupShare': 'Send a Backup…',
      'backupImport': 'Import a Backup…',
      'backupImportBody': 'Replaces the library on this phone.',
      'ongakuSection': 'From Ongaku',
      'ongakuSteps':
          'In Ongaku, open Settings > "Backup user data" and save both '
          'files (user.hive and settings.hive). Then come back here and '
          'choose them together: liked songs, playlists, history and '
          'settings move to Breeze.',
      'ongakuOpen': 'Open Ongaku',
      'ongakuChoose': 'Choose the Ongaku Files…',
      'ongakuChooseBody': 'Both .hive files, or a backup file.',
      'ongakuEntry': 'Import from Ongaku',
      'ongakuEntryBody': 'Bring your Ongaku library to Breeze.',
      'ongakuWelcomeTitle': 'Coming from Ongaku?',
      'ongakuWelcomeBody':
          'Breeze takes over from Ongaku. Bring your liked songs, playlists, '
          'history and settings in two steps.',
      'ongakuWelcomeImport': 'Import',
      'ongakuWelcomeLater': 'Later',
      'ongakuNotOpened': 'Ongaku could not be opened.',
      'backupLast': 'Last backup',
      'backupNever': 'No backup yet',
      'backupOld': 'Your last backup is more than a month old.',
      'backupSaved': 'Library saved',
      'backupCancelled': 'Backup cancelled',
      'backupFailed': 'The backup could not be made.',
      'restoreConfirmTitle': 'Replace your library?',
      'restoreConfirmBody':
          'The library on this phone (playlists, liked songs, statistics and '
          'settings) will be replaced by this backup from {date}. A copy of '
          'the current library is kept on this phone.',
      'restoreConfirmBodyUndated':
          'The library on this phone (playlists, liked songs, statistics and '
          'settings) will be replaced by this backup. A copy of the current '
          'library is kept on this phone.',
      'restoreReplace': 'Replace',
      'restoreDone': 'Library restored',
      'restoreInvalid': 'This file is not a valid backup.',
      'restoreFailed':
          'The library could not be restored. Nothing was changed.',
      'restoreUndo': 'Go back to the library before the import',
      'restoreUndoBody': 'Copy kept on {date}',
      'backupContents': 'In this backup',
      'summaryPlaylistsOne': '{n} playlist',
      'summaryPlaylistsMany': '{n} playlists',
      'summaryFoldersOne': '{n} folder',
      'summaryFoldersMany': '{n} folders',
      'summaryLikedOne': '{n} liked song',
      'summaryLikedMany': '{n} liked songs',
      'summaryLocalOne': '{n} local file',
      'summaryLocalMany': '{n} local files',
      'summaryStats': 'Listening statistics',
      'summarySettings': 'Settings, theme and calibrated sound',
      'backupLegacy':
          'Older backups (user.hive and settings.hive, picked together) are '
          'accepted too.',
      'yourLibrary': 'Your Library',
      'restoreSection': 'Restore',
      'working': 'Please wait…',
      'restoreNewer':
          'This backup was made by a newer version of the app. Update the '
          'app, then import it again.',
      'undoConfirmTitle': 'Undo the import?',
      'undoConfirmBody':
          'Your library will go back to how it was before the last import.',
      'undo': 'Undo',
    },
    'fr': {
      'filters': 'Filtres',
      'filterDownloaded': 'Téléchargés',
      'filterOnDevice': 'Sur le téléphone',
      'filterLiked': 'Aimés',
      'layoutGrid': 'Afficher en grille',
      'layoutList': 'Afficher en liste',
      'newPlaylist': 'Nouvelle playlist',
      'newFolder': 'Nouveau dossier',
      'folders': 'Dossiers',
      'myPlaylists': 'Mes playlists',
      'addedPlaylists': 'Playlists ajoutées',
      'likedPlaylists': 'Playlists aimées',
      'downloadedPlaylists': 'Playlists téléchargées',
      'collections': 'Playlists et albums',
      'songs': 'Titres',
      'folderName': 'Nom du dossier',
      'renameFolder': 'Renommer le dossier',
      'deleteFolder': 'Supprimer le dossier',
      'deleteFolderBody': 'Ses playlists retournent dans votre bibliothèque.',
      'folderEmpty': 'Ce dossier est vide',
      'folderEmptyBody':
          'Ajoutez des playlists de votre bibliothèque, ou déplacez-en une '
          'ici depuis son menu.',
      'addPlaylists': 'Ajouter des playlists',
      'moveToFolder': 'Déplacer dans un dossier',
      'removeFromFolder': 'Retirer du dossier',
      'movedTo': 'Déplacée dans {name}',
      'create': 'Créer',
      'rename': 'Renommer',
      'cancel': 'Annuler',
      'delete': 'Supprimer',
      'pin': 'Épingler',
      'unpin': 'Désépingler',
      'deletePlaylist': 'Supprimer la playlist',
      'deletePlaylistBody':
          'Cette playlist sera retirée de votre bibliothèque.',
      'playlistCountOne': '{n} playlist',
      'playlistCountMany': '{n} playlists',
      'songCountOne': '{n} titre',
      'songCountMany': '{n} titres',
      'noPlaylists': 'Aucune playlist pour l\'instant',
      'noPlaylistsBody': 'Créez une playlist, ou un dossier pour les ranger.',
      'filterEmptyDownloaded':
          'Rien de téléchargé pour l\'instant. Téléchargez un titre ou une '
          'playlist pour l\'écouter sans connexion.',
      'filterEmptyOnDevice':
          'Aucune musique du téléphone pour l\'instant. Ajoutez des fichiers '
          'ou un dossier dans Fichiers locaux.',
      'filterEmptyLiked':
          'Les titres et playlists que vous aimez apparaîtront ici.',
      'openLocalFiles': 'Ouvrir Fichiers locaux',
      'moreActions': 'Plus d\'actions',
      'inFolder': 'Dans ce dossier',
      'noOtherFolder': 'Aucun autre dossier pour l\'instant.',
      'selectNone': 'Sélectionnez des titres',
      'selectedOne': '{n} sélectionné',
      'selectedMany': '{n} sélectionnés',
      'selectHint': 'Sélectionner',
      'selectAll': 'Tout sélectionner',
      'deselectAll': 'Tout désélectionner',
      'exitSelection': 'Annuler la sélection',
      'actAddToPlaylist': 'Ajouter à une playlist',
      'actPlayNext': 'Lire ensuite',
      'actAddToQueue': 'Ajouter à la file',
      'actDownload': 'Télécharger',
      'actRemoveDownload': 'Supprimer le téléchargement',
      'actRemoveFromPlaylist': 'Retirer de la playlist',
      'actRemoveFromLiked': 'Retirer des titres aimés',
      'actRemoveFromHistory': 'Retirer de l\'historique',
      'removeFromPlaylistQOne': 'Retirer ce titre de la playlist ?',
      'removeFromPlaylistQMany': 'Retirer {n} titres de la playlist ?',
      'removeFromLikedQOne': 'Retirer ce titre de vos titres aimés ?',
      'removeFromLikedQMany': 'Retirer {n} titres de vos titres aimés ?',
      'removeFromHistoryQOne': 'Retirer ce titre de votre historique ?',
      'removeFromHistoryQMany': 'Retirer {n} titres de votre historique ?',
      'removeDownloadsQOne':
          'Supprimer le téléchargement de ce titre ? Il reste dans votre '
          'bibliothèque.',
      'removeDownloadsQMany':
          'Supprimer le téléchargement de {n} titres ? Ils restent dans votre '
          'bibliothèque.',
      'queuedOne': '1 titre ajouté à la file',
      'queuedMany': '{n} titres ajoutés à la file',
      'playingNextOne': '1 titre sera lu ensuite',
      'playingNextMany': '{n} titres seront lus ensuite',
      'downloadingOne': 'Téléchargement d\'un titre…',
      'downloadingMany': 'Téléchargement de {n} titres…',
      'downloadedOne': '1 titre téléchargé',
      'downloadedMany': '{n} titres téléchargés',
      'downloadFailedOne': '1 titre n\'a pas pu être téléchargé',
      'downloadFailedMany': '{n} titres n\'ont pas pu être téléchargés',
      'nothingToDownload': 'Ces titres sont déjà sur le téléphone',
      'removedOne': '1 titre retiré',
      'removedMany': '{n} titres retirés',
      'downloadsRemovedOne': '1 téléchargement supprimé',
      'downloadsRemovedMany': '{n} téléchargements supprimés',
      'recapTitle': 'Votre année {year} en musique',
      'recapBannerTitle': 'Votre année {year}',
      'recapBannerBody': 'Vos minutes, vos titres et vos artistes de l\'année.',
      'recapBannerCta': 'Découvrir',
      'recapSoFar': 'Depuis le 1er janvier',
      'recapIntroBody': 'Voici ce que vous avez écouté sur {app}.',
      'recapMinutesTitle': 'Minutes d\'écoute',
      'recapMinutesStart': 'Un joli début.',
      'recapMinutesHoursOne': 'Soit une heure de musique.',
      'recapMinutesHoursMany': 'Soit {n} heures de musique.',
      'recapMinutesDaysOne': 'Soit plus d\'une journée entière de musique.',
      'recapMinutesDaysMany': 'Soit plus de {n} jours de musique.',
      'recapBestMonth': 'Votre mois le plus musical : {month}',
      'recapTopSongTitle': 'Votre titre n°1',
      'recapPlayedOne': 'Écouté une fois',
      'recapPlayedMany': 'Écouté {n} fois',
      'recapTopSongsTitle': 'Vos titres préférés',
      'recapTopArtistsTitle': 'Vos artistes préférés',
      'recapMomentTitle': 'Votre moment musique',
      'recapMoment': 'Le {day}, vers {hour}',
      'recapPart_morning': 'Votre musique, c\'est surtout le matin.',
      'recapPart_afternoon': 'Votre musique, c\'est surtout l\'après-midi.',
      'recapPart_evening': 'Votre musique, c\'est surtout le soir.',
      'recapPart_night': 'Votre musique, c\'est surtout la nuit.',
      'recapMomentNote': 'Estimé à partir de vos écoutes.',
      'recapDiscoveriesTitle': 'Vos découvertes',
      'recapDistinctSongsOne': '{n} titre',
      'recapDistinctSongsMany': '{n} titres différents',
      'recapDistinctArtistsOne': 'd\'un seul artiste',
      'recapDistinctArtistsMany': 'de {n} artistes',
      'recapGenreTitle': 'Votre genre de l\'année',
      'recapOutroTitle': 'Merci pour cette année en musique',
      'recapOutroThin':
          'Continuez d\'écouter : votre récap s\'enrichit au fil des '
          'semaines.',
      'recapNotEnoughTitle': 'Pas encore assez d\'écoutes',
      'recapNotEnoughBody':
          'Écoutez quelques titres et revenez : votre récap {year} se '
          'remplit au fil de vos écoutes.',
      'recapStatsOff':
          'Les statistiques d\'écoute sont désactivées. Activez-les dans '
          'Statistiques d\'écoute pour avoir votre récap.',
      'recapShare': 'Partager',
      'recapShareText': 'Mon année {year} en musique sur {app}',
      'recapClose': 'Fermer',
      'recapNext': 'Suivant',
      'recapPrevious': 'Précédent',
      'recapStatMinutes': 'minutes',
      'recapStatSongs': 'titres',
      'recapStatArtists': 'artistes',
      'recapStatTopSong': 'N°1',
      'recapYouRow': 'Votre année en musique',
      'recapYouRowBody': 'Votre récap {year}, carte après carte',
      'recapMinutesOne': '{n} min',
      'recapMinutesMany': '{n} min',
      'recapShareFailed': 'L\'image n\'a pas pu être partagée.',
      'backupTitle': 'Sauvegarde',
      'backupEntry': 'Sauvegarde et restauration',
      'backupEntryNever': 'Jamais sauvegardée',
      'backupEntryLast': 'Dernière sauvegarde : {date}',
      'backupIntro':
          'Enregistrez toute votre bibliothèque dans un seul fichier : '
          'playlists et dossiers, titres aimés, historique, statistiques '
          'd\'écoute, liste des fichiers locaux, thème, son calibré et '
          'réglages.',
      'backupNotIncluded':
          'Les titres téléchargés et les fichiers audio eux-mêmes ne sont pas '
          'inclus.',
      'backupExport': 'Exporter la bibliothèque',
      'backupShare': 'Envoyer une sauvegarde…',
      'backupImport': 'Importer une sauvegarde…',
      'backupImportBody': 'Remplace la bibliothèque de ce téléphone.',
      'ongakuSection': 'Depuis Ongaku',
      'ongakuSteps':
          'Dans Ongaku, ouvrez Paramètres > « Sauvegarder les données '
          'utilisateur » et enregistrez les deux fichiers (user.hive et '
          'settings.hive). Revenez ensuite ici pour les choisir ensemble : '
          'titres aimés, playlists, historique et réglages passent dans '
          'Breeze.',
      'ongakuOpen': 'Ouvrir Ongaku',
      'ongakuChoose': 'Choisir les fichiers d\'Ongaku…',
      'ongakuChooseBody':
          'Les deux fichiers .hive, ou un fichier de sauvegarde.',
      'ongakuEntry': 'Importer depuis Ongaku',
      'ongakuEntryBody': 'Retrouvez votre bibliothèque d\'Ongaku dans Breeze.',
      'ongakuWelcomeTitle': 'Vous utilisiez Ongaku ?',
      'ongakuWelcomeBody':
          'Breeze prend la suite d\'Ongaku. Retrouvez vos titres aimés, vos '
          'playlists, votre historique et vos réglages en deux étapes.',
      'ongakuWelcomeImport': 'Importer',
      'ongakuWelcomeLater': 'Plus tard',
      'ongakuNotOpened': 'Impossible d\'ouvrir Ongaku.',
      'backupLast': 'Dernière sauvegarde',
      'backupNever': 'Aucune sauvegarde pour l\'instant',
      'backupOld': 'Votre dernière sauvegarde date de plus d\'un mois.',
      'backupSaved': 'Bibliothèque enregistrée',
      'backupCancelled': 'Sauvegarde annulée',
      'backupFailed': 'La sauvegarde n\'a pas pu être faite.',
      'restoreConfirmTitle': 'Remplacer votre bibliothèque ?',
      'restoreConfirmBody':
          'La bibliothèque de ce téléphone (playlists, titres aimés, '
          'statistiques et réglages) sera remplacée par cette sauvegarde du '
          '{date}. Une copie de la bibliothèque actuelle est gardée sur ce '
          'téléphone.',
      'restoreConfirmBodyUndated':
          'La bibliothèque de ce téléphone (playlists, titres aimés, '
          'statistiques et réglages) sera remplacée par cette sauvegarde. '
          'Une copie de la bibliothèque actuelle est gardée sur ce téléphone.',
      'restoreReplace': 'Remplacer',
      'restoreDone': 'Bibliothèque restaurée',
      'restoreInvalid': 'Ce fichier n\'est pas une sauvegarde valide.',
      'restoreFailed':
          'La bibliothèque n\'a pas pu être restaurée. Rien n\'a été modifié.',
      'restoreUndo': 'Revenir à la bibliothèque d\'avant l\'import',
      'restoreUndoBody': 'Copie gardée le {date}',
      'backupContents': 'Dans cette sauvegarde',
      'summaryPlaylistsOne': '{n} playlist',
      'summaryPlaylistsMany': '{n} playlists',
      'summaryFoldersOne': '{n} dossier',
      'summaryFoldersMany': '{n} dossiers',
      'summaryLikedOne': '{n} titre aimé',
      'summaryLikedMany': '{n} titres aimés',
      'summaryLocalOne': '{n} fichier local',
      'summaryLocalMany': '{n} fichiers locaux',
      'summaryStats': 'Statistiques d\'écoute',
      'summarySettings': 'Réglages, thème et son calibré',
      'backupLegacy':
          'Les anciennes sauvegardes (user.hive et settings.hive, choisis '
          'ensemble) sont aussi acceptées.',
      'yourLibrary': 'Votre bibliothèque',
      'restoreSection': 'Restaurer',
      'working': 'Patientez…',
      'restoreNewer':
          'Cette sauvegarde vient d\'une version plus récente de '
          'l\'application. Mettez l\'application à jour, puis importez-la '
          'à nouveau.',
      'undoConfirmTitle': 'Annuler l\'import ?',
      'undoConfirmBody':
          'Votre bibliothèque reviendra à son état d\'avant le dernier '
          'import.',
      'undo': 'Annuler l\'import',
    },
  };
}
