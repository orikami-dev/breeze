/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Functions called from Musify's own files (lines marked `// Ondéa:`),
/// kept small so upstream merges stay easy.
library;

import 'dart:async';

import 'package:musify/ongaku/storage/download_flow.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';
import 'package:musify/ongaku/storage/smart_downloads.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';
import 'package:musify/services/common_services.dart' show userOfflineSongs;
import 'package:musify/services/data_manager.dart' show addOrUpdateData;
import 'package:musify/services/settings_manager.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    show AudioOnlyStreamInfo;

export 'package:musify/ongaku/storage/storage_settings.dart'
    show ondeaDownloadsRoot;

const _qualityZoneKey = #ondeaQuality;

/// The audio quality to pick now: Musify's setting ([wifiQuality], read
/// from `audioQualitySetting` when not given) on Wi-Fi, the mobile data
/// choice (or 'low' with the data saver) on mobile data, and the download
/// quality inside a download. Wraps Musify's reads of
/// `audioQualitySetting.value` where a stream is chosen or cached.
String ondeaAudioQuality([String? wifiQuality]) {
  final override = Zone.current[_qualityZoneKey];
  return effectiveStreamQuality(
    wifiQuality: wifiQuality ?? audioQualitySetting.value,
    mobileQuality: ondeaMobileQuality.value,
    metered: ondeaOnMeteredNetwork,
    dataSaver: ondeaDataSaver.value,
    override: override is String ? override : null,
  );
}

/// Runs [action] with [quality] as the audio quality, as a download does
/// (Breeze 2.2: « Alléger les téléchargements » fetches 'eco' streams).
Future<T> ondeaWithAudioQuality<T>(
  String quality,
  Future<T> Function() action,
) => runZoned(action, zoneValues: {_qualityZoneKey: quality});

/// Breeze 2.2: the stream « Économe » downloads, from Musify's pool of
/// compatible streams ([selectEconomyStream]).
AudioOnlyStreamInfo ondeaEconomyStream(List<AudioOnlyStreamInfo> pool) {
  final index = selectEconomyStream([
    for (final s in pool)
      (bitrateKbps: s.bitrate.kiloBitsPerSecond.round(), codec: s.audioCodec),
  ]);
  return pool[index ?? pool.length - 1];
}

/// Whether Musify may resolve the next songs ahead of time.
bool ondeaShouldPreload() => shouldPreload(
  metered: ondeaOnMeteredNetwork,
  dataSaver: ondeaDataSaver.value,
);

/// Wraps Musify's `makeSongOffline`: the song joins the download queue
/// (kept across restarts, one download per song at a time) and is fetched
/// at the download quality.
Future<bool> ondeaTrackedDownload(
  dynamic song,
  Future<bool> Function(dynamic song) download,
) async {
  final storage = OndeaStorage.instance;
  final moving = storage.moving;
  if (moving != null) await moving;

  final smart = isSmartDownloadZone;
  Future<bool> run() => runZoned(
    () => download(song),
    zoneValues: {
      _qualityZoneKey: ondeaDownloadQuality.value ?? audioQualitySetting.value,
    },
  );

  final tracker = storage.tracker;
  final ok = tracker == null
      ? await run()
      : await tracker.track(song, run, smart: smart);
  if (ok && !smart && song is Map) {
    // Downloaded by hand: no longer a smart download to tidy away.
    unawaited(forgetSmartDownload(song['ytid']?.toString()));
  }
  return ok;
}

/// Breeze 2.3: Musify's list of downloads for pages and lists that show
/// it: changes at most once every 2 s during a batch of downloads (the
/// first change at once). The value is always the current list. Rows that
/// show one song's state keep listening to [userOfflineSongs] (cheap).
final ondeaOfflineSongsView = CoalescedValueListenable<List>(userOfflineSongs);

/// Breeze 2.3: Musify's list of downloads changed after a download: written
/// a few seconds later, with the songs finished meanwhile, instead of once
/// per song (each write encodes the whole list on the UI thread and appends
/// it to Hive's file). Written at once when storage has not started (tests).
Future<void> ondeaSaveOfflineSongs() async {
  final storage = OndeaStorage.instance;
  if (storage.tracker == null) {
    await addOrUpdateData<List>(
      'userNoBackup',
      'offlineSongs',
      userOfflineSongs.value,
    );
    return;
  }
  storage.offlineSongsSave.schedule();
}

/// Breeze 2.3: stores [entry] in place of the download at [index] without
/// telling every page listening to the list (SponsorBlock segments: only
/// read when the song plays), then saves the list. False when the list
/// cannot be changed in place.
bool ondeaReplaceOfflineSongQuietly(int index, Map entry) {
  try {
    userOfflineSongs.value[index] = entry;
  } catch (_) {
    return false;
  }
  unawaited(ondeaSaveOfflineSongs());
  return true;
}

/// Breeze 2.3: a song of a playlist download: when the download is
/// cancelled while the song waits for its turn, it does not start.
Future<T> ondeaCancellableDownload<T>(
  bool Function() cancelled,
  Future<T> Function() action,
) => runCancellableDownload(cancelled, action);

/// Plays a song kept in the listening cache from its file: sets
/// `audioPath` like Musify does for downloads. Not with SponsorBlock (its
/// segments are only kept for downloads) nor for live streams.
Future<bool> ondeaUseListenCache(Map songData) async {
  final cache = OndeaStorage.instance.listenCache;
  final id = songData['ytid']?.toString();
  if (cache == null || id == null || songData['isLive'] == true) return false;
  if (sponsorBlockSupport.value) return false;
  final file = await cache.fileFor(id);
  if (file == null) return false;
  songData['audioPath'] = file.path;
  return true;
}

/// A playlist download starts: remembered until it ends, so it goes on
/// after a restart.
Future<void> ondeaRememberPlaylistDownload(Map playlist) async =>
    OndeaStorage.instance.tracker?.rememberPlaylist(playlist);

/// A playlist download ended (done, failed or cancelled).
Future<void> ondeaForgetPlaylistDownload(String? playlistId) async {
  if (playlistId == null) return;
  await OndeaStorage.instance.tracker?.forgetPlaylist(playlistId);
}

/// A song title for display: noise removed, guests split out. Stored data
/// is never changed.
String ondeaDisplayTitle(Object? title, [Object? artist]) {
  final text = title?.toString() ?? '';
  if (text.isEmpty) return text;
  return cleanTrackTitle(text, artist: artist?.toString()).title;
}

/// The artist line for display: " - Topic" removed, guests from the title
/// added ("Artist, Guest & Guest").
String ondeaDisplayArtist(Object? artist, [Object? title]) {
  final text = artist?.toString() ?? '';
  if (text.isEmpty) return text;
  final track = cleanTrackTitle(title?.toString() ?? '', artist: text);
  return track.artistLine.isEmpty ? text : track.artistLine;
}
