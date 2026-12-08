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

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:path_provider/path_provider.dart';

/// A place downloads can live in.
class DownloadVolume {
  const DownloadVolume(this.root, {required this.removable});

  /// Folder that holds `tracks/` and `artworks/`.
  final String root;

  /// A memory card (else the app's internal storage).
  final bool removable;
}

/// The app's internal storage, then each memory card Android reports.
/// The folders are the app's own on each volume: no permission needed,
/// removed with the app.
Future<List<DownloadVolume>> downloadVolumes() async {
  final volumes = [DownloadVolume(applicationDirPath, removable: false)];
  if (!Platform.isAndroid) return volumes;
  try {
    final dirs = await getExternalStorageDirectories() ?? const [];
    for (final dir in dirs) {
      // The first is the shared internal storage ("emulated"), not a card.
      if (dir.path.startsWith('/storage/emulated/')) continue;
      volumes.add(DownloadVolume('${dir.path}/Breeze', removable: true));
    }
  } catch (e) {
    logger.log('Could not list storage volumes', error: e);
  }
  return volumes;
}

/// Why a move did not happen.
enum MoveProblem { busy, notEnoughSpace, failed }

class MoveResult {
  const MoveResult({this.moved = 0, this.failed = 0, this.problem});

  final int moved;
  final int failed;
  final MoveProblem? problem;

  bool get ok => problem == null && failed == 0;
}

String _baseName(String path) => path.split(Platform.pathSeparator).last;

/// Moves every downloaded song (audio and artwork) to [root], then points
/// the library at the new files and deletes the old ones. A file that
/// cannot be copied stays where it was, still playable. New downloads wait
/// until the move ends.
Future<MoveResult> moveDownloads(
  String root, {
  void Function(int done, int total)? onProgress,
}) async {
  final storage = OndeaStorage.instance;
  if (storage.moving != null ||
      offlinePlaylistService.activeDownloads.isNotEmpty ||
      (storage.tracker?.pending.value ?? 0) > 0) {
    return const MoveResult(problem: MoveProblem.busy);
  }
  final done = Completer<void>();
  storage.moving = done.future;
  try {
    return await _move(root, onProgress);
  } finally {
    storage.moving = null;
    done.complete();
  }
}

Future<MoveResult> _move(
  String root,
  void Function(int done, int total)? onProgress,
) async {
  final tracks = Directory('$root/${FilePaths.tracksDir}');
  final artworks = Directory('$root/${FilePaths.artworksDir}');

  // Files to copy, with their size.
  final sources = <String, int>{};
  for (final song in userOfflineSongs.value) {
    if (song is! Map) continue;
    for (final key in const ['audioPath', 'artworkPath']) {
      final path = song[key]?.toString();
      if (path == null || path.isEmpty || path.startsWith('$root/')) continue;
      final file = File(path);
      if (await file.exists()) sources[path] = await file.length();
    }
  }

  try {
    await tracks.create(recursive: true);
    await artworks.create(recursive: true);
  } catch (e) {
    logger.log('Download folder unavailable', error: e);
    return const MoveResult(problem: MoveProblem.failed);
  }

  final needed = sources.values.fold<int>(0, (sum, b) => sum + b);
  final space = await volumeSpace(root);
  if (space != null && space.free < needed + 50 * 1000 * 1000) {
    return const MoveResult(problem: MoveProblem.notEnoughSpace);
  }

  final moved = <String, String>{};
  var failed = 0;
  var index = 0;
  for (final MapEntry(key: source, value: size) in sources.entries) {
    onProgress?.call(index++, sources.length);
    final isAudio = source.contains('/${FilePaths.tracksDir}/');
    final target =
        '${isAudio ? tracks.path : artworks.path}/${_baseName(source)}';
    try {
      final copy = await File(source).copy(target);
      if (await copy.length() != size) throw const FileSystemException('size');
      moved[source] = target;
    } catch (e) {
      failed++;
      try {
        await File(target).delete();
      } catch (_) {}
    }
  }
  onProgress?.call(sources.length, sources.length);

  // Point the library at the copies, then forget the old files.
  Map relink(Map song) => {
    ...song,
    for (final key in const ['audioPath', 'artworkPath'])
      if (moved.containsKey(song[key]?.toString()))
        key: moved[song[key].toString()],
  };
  Object? relinkAny(Object? song) => song is Map ? relink(song) : song;
  userOfflineSongs.value = userOfflineSongs.value.map(relinkAny).toList();
  offlinePlaylistService.offlinePlaylists.value = offlinePlaylistService
      .offlinePlaylists
      .value
      .map(
        (playlist) => playlist is Map
            ? {
                ...playlist,
                'list': (playlist['list'] as List? ?? const [])
                    .map(relinkAny)
                    .toList(),
              }
            : playlist,
      )
      .toList();
  await addOrUpdateData<List>(
    'userNoBackup',
    'offlineSongs',
    userOfflineSongs.value,
  );
  await addOrUpdateData<List>(
    'userNoBackup',
    'offlinePlaylists',
    offlinePlaylistService.offlinePlaylists.value,
  );
  ondeaDownloadRoot.value = root == applicationDirPath ? null : root;
  resetDownloadsRootCheck();

  for (final source in moved.keys) {
    try {
      await File(source).delete();
    } catch (_) {}
  }
  unawaited(OndeaStorage.instance.refresh());
  return MoveResult(moved: moved.length, failed: failed);
}
