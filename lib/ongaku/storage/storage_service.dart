/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/ongaku/storage/artwork/cover_store.dart';
import 'package:musify/ongaku/storage/download_flow.dart';
import 'package:musify/ongaku/storage/download_queue.dart';
import 'package:musify/ongaku/storage/listen_cache.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart'
    show addOrUpdateData, clearCache;
import 'package:musify/services/io_service.dart';
import 'package:musify/services/lyrics_manager.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/artwork_provider.dart';
import 'package:path_provider/path_provider.dart';

/// Keys of Hive's `cache` box that hold lyrics (Ongaku's synced lyrics).
const lyricsCacheKeyPrefixes = ['ongakuLrc_'];

/// Folders under the app's documents that may hold saved lyrics.
const lyricsDirectoryNames = ['lyrics', 'ondea_lyrics', 'ongaku_lyrics'];

/// Ondéa's storage: the listening cache, the download queue, measuring and
/// emptying each category of the Stockage page.
class OndeaStorage {
  OndeaStorage._();

  static final instance = OndeaStorage._();

  ListenCache? _listenCache;
  DownloadTracker? _tracker;
  Directory? _temporary;
  bool _started = false;

  /// The listening cache, once loaded.
  ListenCache? get listenCache => _listenCache;

  /// The download queue, once Hive is open.
  DownloadTracker? get tracker => _tracker;

  /// Measured sizes, refreshed by [refresh] and after each change.
  final breakdown = ValueNotifier<StorageBreakdown?>(null);

  /// Set while downloads move to another folder: new downloads wait.
  Future<void>? moving;

  /// Breeze 2.3: whether a song plays from the network now (set at start):
  /// downloads then leave it room (see [downloadConcurrency]).
  bool Function()? streamingNow;

  /// Breeze 2.3: downloads running at once, for the whole app.
  late final slots = DownloadSlots(
    capacity: () => downloadConcurrency(
      metered: ondeaOnMeteredNetwork,
      dataSaver: ondeaDataSaver.value,
      streamingNow: streamingNow?.call() ?? false,
    ),
  );

  /// Breeze 2.3: Musify's list of downloads (`offlineSongs`), written once
  /// every few seconds during a batch instead of after every song.
  late final offlineSongsSave = CoalescedSave(
    () => addOrUpdateData<List>(
      'userNoBackup',
      'offlineSongs',
      userOfflineSongs.value,
    ),
  );

  /// Measures under [directory] instead of the system's temporary folder.
  @visibleForTesting
  void useTemporaryDirectory(Directory directory) => _temporary = directory;

  /// Writes the list of downloads now if it changed (end of a batch, app
  /// paused or closed), then lets the songs it holds leave the queue.
  Future<void> flushDownloads() async {
    await offlineSongsSave.flush();
    if (!offlineSongsSave.dirty) await _tracker?.releaseDone();
  }

  /// Opens the stores. Called once at start, after Hive.
  Future<void> init() async {
    if (_started) return;
    _started = true;
    _tracker = DownloadTracker(HiveDownloadQueueStore(), slots: slots)
      ..holdDone = true
      ..refresh();
    // Breeze 2.3: the songs downloaded leave the queue once the list of
    // downloads holding them is on disk; the list is written as soon as the
    // last download of a batch ends.
    offlineSongsSave.addAfterWriteListener(
      () => unawaited(_tracker?.releaseDone()),
    );
    slots.addIdleListener(() => unawaited(flushDownloads()));
    try {
      _temporary = await getTemporaryDirectory();
      final cache = ListenCache(
        Directory('${_temporary!.path}/ondea_listen_cache'),
      );
      await cache.load();
      _listenCache = cache;
      await cache.enforce(ondeaCacheMaxBytes.value);
    } catch (e, stackTrace) {
      logger.log(
        'Listening cache could not start',
        error: e,
        stackTrace: stackTrace,
      );
    }
    await openCoverStore();
  }

  /// Folders holding downloads: the current one, the app's own and every
  /// folder a downloaded song points at (after a move to a card).
  Set<String> downloadRoots() {
    final appDir = _applicationDir;
    if (appDir == null) return const {};
    final roots = <String>{appDir, ondeaDownloadsRoot()};
    for (final song in userOfflineSongs.value) {
      if (song is! Map) continue;
      final path = song['audioPath']?.toString();
      if (path == null || path.isEmpty) continue;
      final tracks = File(path).parent;
      if (tracks.path.endsWith('/${FilePaths.tracksDir}')) {
        roots.add(tracks.parent.path);
      }
    }
    return roots;
  }

  int _lyricsBytesInCache() {
    if (!Hive.isBoxOpen('cache')) return 0;
    final box = Hive.box('cache');
    var total = 0;
    for (final key in box.keys) {
      final name = key.toString();
      if (lyricsCacheKeyPrefixes.any(name.startsWith)) {
        total += estimateEntryBytes(name, box.get(key));
      }
    }
    return total;
  }

  /// Measures every category on disk, and the phone's free space.
  Future<StorageBreakdown> refresh() async {
    final temporary = _temporary ?? await getTemporaryDirectory();
    final cacheBoxPath = Hive.isBoxOpen('cache')
        ? Hive.box('cache').path
        : null;
    final measured = await measureStorage(
      StorageLocations(
        directories: {
          StorageCategory.listenCache: [
            if (_listenCache != null) _listenCache!.directory.path,
          ],
          StorageCategory.downloads: [
            for (final root in downloadRoots()) ...[
              '$root/${FilePaths.tracksDir}',
              '$root/${FilePaths.artworksDir}',
            ],
          ],
          StorageCategory.artwork: [
            '${temporary.path}/${DefaultCacheManager.key}',
          ],
          StorageCategory.lyrics: [
            if (_applicationDir case final appDir?)
              for (final name in lyricsDirectoryNames) '$appDir/$name',
          ],
          StorageCategory.other: [temporary.path],
        },
        files: {
          StorageCategory.other: [?cacheBoxPath],
        },
        extraBytes: {StorageCategory.lyrics: _lyricsBytesInCache()},
      ),
    );
    final appDir = _applicationDir;
    final space = appDir == null ? null : await volumeSpace(appDir);
    final result = measured.copyWith(
      freeBytes: space?.free,
      totalBytes: space?.total,
    );
    breakdown.value = result;
    return result;
  }

  /// The app's documents folder, or null while it is not known yet (early
  /// start, tests): the page then measures what it can instead of failing.
  String? get _applicationDir {
    try {
      return applicationDirPath;
    } on Error {
      return null;
    }
  }

  String? get _playingId {
    try {
      return currentSongId?.call();
    } catch (_) {
      return null;
    }
  }

  /// Set at start: the id of the song playing, kept when emptying.
  String? Function()? currentSongId;

  /// Empties one category. Returns false when it failed.
  Future<bool> clear(StorageCategory category) async {
    try {
      switch (category) {
        case StorageCategory.listenCache:
          final playing = _playingId;
          await _listenCache?.clear(keep: {?playing});
        case StorageCategory.downloads:
          await _clearDownloads();
        case StorageCategory.artwork:
          await DefaultCacheManager().emptyCache();
          final temporary = _temporary ?? await getTemporaryDirectory();
          await _deleteContents(
            Directory('${temporary.path}/${DefaultCacheManager.key}'),
          );
          PaintingBinding.instance.imageCache
            ..clear()
            ..clearLiveImages();
          ArtworkProvider.clearCache();
        case StorageCategory.lyrics:
          await _clearCacheBox(lyrics: true);
          for (final name in lyricsDirectoryNames) {
            await _deleteContents(Directory('$applicationDirPath/$name'));
          }
          LyricsManager.clearCache();
          lastFetchedLyrics = null;
        case StorageCategory.other:
          await _clearCacheBox(lyrics: false);
          await _clearTemporaryLeftovers();
      }
      return true;
    } catch (e, stackTrace) {
      logger.log(
        'Could not empty ${category.name}',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    } finally {
      unawaited(refresh());
    }
  }

  Future<void> _clearDownloads() async {
    await offlinePlaylistService.deleteAllDownloads();
    // Files left in folders no longer used (an earlier card, the app's own
    // folder after a move).
    for (final root in downloadRoots()) {
      await _deleteContents(Directory('$root/${FilePaths.tracksDir}'));
      await _deleteContents(Directory('$root/${FilePaths.artworksDir}'));
    }
    await _tracker?.store.writeSongs(const []);
    await _tracker?.store.writePlaylists(const []);
    _tracker?.refresh();
    await clearSmartDownloadIds();
  }

  /// Hive's cache box holds both lyrics and Musify's cached answers (song
  /// addresses, playlists, searches): empty one kind, keep the other.
  Future<void> _clearCacheBox({required bool lyrics}) async {
    if (!Hive.isBoxOpen('cache')) return;
    final box = Hive.box('cache');
    bool isLyrics(Object? key) {
      final name = key.toString();
      return lyricsCacheKeyPrefixes.any(name.startsWith);
    }

    if (lyrics) {
      await box.deleteAll(box.keys.where(isLyrics).toList());
    } else {
      // Musify's clearCache also forgets its in-memory copies; the lyrics
      // are put back afterwards.
      final kept = {
        for (final key in box.keys.where(isLyrics)) key: box.get(key),
      };
      await clearCache();
      if (kept.isNotEmpty) await box.putAll(kept);
    }
    await box.compact();
  }

  Future<void> _clearTemporaryLeftovers() async {
    final temporary = _temporary ?? await getTemporaryDirectory();
    final keep = {
      if (_listenCache != null) _listenCache!.directory.path,
      '${temporary.path}/${DefaultCacheManager.key}',
    };
    final limit = DateTime.now().subtract(const Duration(minutes: 30));
    try {
      await for (final entity in temporary.list(followLinks: false)) {
        if (keep.contains(entity.path)) continue;
        try {
          // A file being written (an update download) is recent: kept.
          final stat = await entity.stat();
          if (stat.modified.isAfter(limit)) continue;
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  static Future<void> _deleteContents(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Downloads [song] into the listening cache, when the cache may grow:
  /// free network (Wi-Fi), not already downloaded or cached, not a local
  /// file nor a live stream, enough free space.
  Future<bool> fillListenCache(Map song) async {
    final cache = _listenCache;
    final id = song['ytid']?.toString();
    if (cache == null || id == null || !isSafeCacheId(id)) return false;
    if (offlineMode.value || !ondeaOnFreeNetwork) return false;
    // Breeze 2.1: songs of other sources are not cached (yet).
    if (song['isLive'] == true || isNotYoutubeSongId(id)) return false;
    if (cache.contains(id) || isSongAlreadyOffline(id)) return false;
    final space = await volumeSpace(cache.directory.path);
    if (space != null && space.free < _minimumFreeBytes) return false;

    final part = cache.partFileFor(id);
    IOSink? sink;
    try {
      final stream = await fetchBestAudioStream(id);
      if (stream == null) return false;
      if (stream.size.totalBytes > 200 * 1000 * 1000) return false;
      sink = part.openWrite();
      await ytClient.videos.streamsClient
          .get(stream)
          .pipe(sink)
          .timeout(const Duration(minutes: 5));
      sink = null;
      final extension = stream.container.name == 'mp4'
          ? 'm4a'
          : stream.container.name.toLowerCase();
      await cache.commit(id, part, extension: extension);
      await cache.enforce(ondeaCacheMaxBytes.value, keep: {id});
      return true;
    } catch (e) {
      logger.log('Listening cache: could not keep a song', error: e);
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {}
      return false;
    }
  }

  /// Keeps this much space free on the phone whatever the cache size.
  static const _minimumFreeBytes = 500 * 1000 * 1000;
}

/// Download queue kept in Hive's `userNoBackup` box, with the downloads:
/// a backup restored on another phone does not start downloads there.
class HiveDownloadQueueStore implements DownloadQueueStore {
  static const songsKey = 'ondeaDownloadQueue';
  static const playlistsKey = 'ondeaDownloadPlaylists';

  Box get _box => Hive.box('userNoBackup');

  List<Map<String, dynamic>> _read(String key) {
    if (!Hive.isBoxOpen('userNoBackup')) return [];
    final raw = _box.get(key);
    if (raw is! List) return [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  @override
  List<Map<String, dynamic>> readSongs() => _read(songsKey);

  @override
  List<Map<String, dynamic>> readPlaylists() => _read(playlistsKey);

  @override
  Future<void> writeSongs(List<Map<String, dynamic>> songs) async {
    if (Hive.isBoxOpen('userNoBackup')) await _box.put(songsKey, songs);
  }

  @override
  Future<void> writePlaylists(List<Map<String, dynamic>> playlists) async {
    if (Hive.isBoxOpen('userNoBackup')) await _box.put(playlistsKey, playlists);
  }
}

/// Ids of the songs smart downloads put on the phone, oldest first.
const smartDownloadsKey = 'ondeaSmartDownloads';

List<String> smartDownloadIds() {
  if (!Hive.isBoxOpen('userNoBackup')) return [];
  final raw = Hive.box('userNoBackup').get(smartDownloadsKey);
  return raw is List ? raw.whereType<String>().toList() : [];
}

Future<void> saveSmartDownloadIds(List<String> ids) async {
  if (!Hive.isBoxOpen('userNoBackup')) return;
  await Hive.box('userNoBackup').put(smartDownloadsKey, ids);
}

Future<void> clearSmartDownloadIds() => saveSmartDownloadIds(const []);
