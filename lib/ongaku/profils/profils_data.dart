/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Profils »: what belongs to one person and what belongs to
/// the device.
///
/// The app keeps reading and writing its usual Hive boxes (`user`,
/// `settings`, `userNoBackup`...): they always hold the profile in use.
/// The other profiles wait in snapshots; a switch saves the profile in
/// use into its snapshot and puts the next one in its place, then the app
/// reloads, as after a backup import.
///
/// Personal (one per profile):
/// * whole boxes ([profilLibraryBoxes]): `user` (favourites, playlists,
///   folders, history, statistics and recaps, local files, liked radios,
///   searches), tastes (`ondea_reco`), hidden songs (`ondea_filtres`),
///   podcasts, resume point (`ondea_resume`), Découverte;
/// * settings ([profilSettingKeys]): theme, colours, home and library
///   layout, sound (calibrated sound, equaliser, crossfade, speed...),
///   shuffle / repeat / autoplay, statistics switch;
/// * device-side ([profilDeviceKeys], never in backups): the downloads
///   list (files are shared, see below), the download queue, smart
///   downloads, scrobbling accounts and queue, the synchro document.
///
/// Device (shared by every profile): language, storage folder and cache,
/// data saver and quality, updates, servers and their credentials,
/// catalogues keys, Local Sync pairing, automatic backup folder, alarms,
/// audio devices, routines, guest mode, Android Auto, crash notes.
///
/// Downloaded files are named after the song: two profiles that download
/// the same song share one file, which is deleted only when no profile
/// keeps it.

/// Boxes held whole by each profile.
const profilLibraryBoxes = <String>[
  'user',
  'ondea_reco',
  'ondea_filtres',
  'ondea_podcasts',
  'ondea_resume',
  'breezeDecouverte',
];

/// Keys of `settings` that each profile keeps for itself.
const profilSettingKeys = <String>{
  // Apparence
  'themeIndex',
  'accentColor',
  'useSystemColor',
  'usePureBlackColor',
  'ongakuPalette',
  'ondeaHomeOrder',
  'ondeaHomeHidden',
  'ongakuLibraryOrder',
  'ongakuHiddenLibraryCategories',
  'playlistSortType',
  'offlineSortType',
  'breezeArtworkColors',
  'breezeAnimatedArtwork',
  'breezeFoldPlayer',
  'breezeGreeting',
  'breezeLastOpen',
  // Son
  'equalizerEnabled',
  'equalizerBandGains',
  'ongakuSoundEnabled',
  'ongakuSoundLayer',
  'ongakuSoundWidening',
  'ongakuSoundProfiles',
  'ongakuCrossfadeMode',
  'ongakuCrossfadeSeconds',
  'ondeaSkipSilence',
  'ondeaEvenVolume',
  'ondeaSmartTransitions',
  'ondeaPlaybackSpeed',
  'ondeaPlaybackSemitones',
  'breezePauseFades',
  // Lecture
  'shuffleEnabled',
  'repeatMode',
  'playNextSongAutomatically',
  'wrappedEnabled',
};

/// Keys of `userNoBackup` that each profile keeps for itself. They stay
/// on the device: never in a backup file.
const profilDeviceKeys = <String>{
  'offlineSongs',
  'offlinePlaylists',
  'ondeaDownloadQueue',
  'ondeaDownloadPlaylists',
  'ondeaSmartDownloads',
  'ondeaScrobbleAccounts',
  'ondeaScrobblePaused',
  'ondeaScrobbleQueue',
  'localSyncDocumentV2',
  'localSyncBaselineV2',
};
