/*
 *     Breeze — an Apple Music style edition of Musify.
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
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// A lighter audio stream for a song, ready to download.
class LightStream {
  const LightStream({
    required this.bitrateKbps,
    required this.codec,
    required this.open,
    this.totalBytes,
  });

  final int bitrateKbps;
  final String codec;

  /// Size announced by the server, when known.
  final int? totalBytes;

  /// Opens the download.
  final Stream<List<int>> Function() open;
}

/// Where « Alléger » is, for the Stockage page.
@immutable
class LightenProgress {
  const LightenProgress({
    this.active = false,
    this.waiting = false,
    this.done = 0,
    this.total = 0,
    this.savedBytes = 0,
  });

  /// A pass is under way (maybe waiting for Wi-Fi).
  final bool active;

  /// Paused until the phone is on Wi-Fi again.
  final bool waiting;

  final int done;
  final int total;

  /// Space saved so far (or by the last pass, once it ended).
  final int savedBytes;

  @override
  bool operator ==(Object other) =>
      other is LightenProgress &&
      other.active == active &&
      other.waiting == waiting &&
      other.done == done &&
      other.total == total &&
      other.savedBytes == savedBytes;

  @override
  int get hashCode => Object.hash(active, waiting, done, total, savedBytes);
}

/// Where the songs left to lighten are kept between launches.
abstract class LightenStore {
  Map<String, dynamic>? read();
  Future<void> write(Map<String, dynamic>? job);
}

class MemoryLightenStore implements LightenStore {
  Map<String, dynamic>? job;

  @override
  Map<String, dynamic>? read() => job;

  @override
  Future<void> write(Map<String, dynamic>? value) async => job = value;
}

/// In `userNoBackup`, with the downloads.
class HiveLightenStore implements LightenStore {
  static const key = 'ondeaLightenJob';

  @override
  Map<String, dynamic>? read() {
    if (!Hive.isBoxOpen('userNoBackup')) return null;
    final raw = Hive.box('userNoBackup').get(key);
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  @override
  Future<void> write(Map<String, dynamic>? job) async {
    if (!Hive.isBoxOpen('userNoBackup')) return;
    final box = Hive.box('userNoBackup');
    await (job == null ? box.delete(key) : box.put(key, job));
  }
}

/// « Alléger les téléchargements »: downloads again, in the « Économe »
/// quality, songs downloaded in a heavier one. No re-encoding on the
/// phone. One song at a time, on Wi-Fi only (paused on mobile data, goes
/// on by itself), kept across restarts, cancellable. The new file is
/// written next to the old one and replaces it only once complete and
/// valid ([isValidLighterFile]): the song stays playable all along. The
/// song playing waits until another plays.
class LightenDownloads {
  LightenDownloads({
    required this.fetch,
    required this.store,
    required this.mayRun,
    required this.readSong,
    required this.updateSong,
    this.playingId,
    this.pendingMove,
    this.afterPass,
    this.retryDelay = const Duration(seconds: 15),
  });

  static final instance = LightenDownloads(
    fetch: _fetchEconomyStream,
    store: HiveLightenStore(),
    mayRun: () => ondeaOnFreeNetwork && !offlineMode.value,
    readSong: (id) {
      final song = getOfflineSongByYtid(id);
      return song.isEmpty ? null : song;
    },
    updateSong: _updateOfflineSong,
    playingId: () => OndeaStorage.instance.currentSongId?.call(),
    pendingMove: () => OndeaStorage.instance.moving,
    afterPass: () => OndeaStorage.instance.refresh(),
  );

  /// The lighter stream of a song, or null when there is none.
  final Future<LightStream?> Function(String id) fetch;
  final LightenStore store;

  /// Whether downloads may run now (Wi-Fi, not offline).
  final bool Function() mayRun;

  /// The downloaded song's map, or null when it is no longer downloaded.
  final Map? Function(String id) readSong;

  /// Saves new fields of a downloaded song.
  final Future<void> Function(String id, Map<String, dynamic> fields)
  updateSong;

  final String? Function()? playingId;

  /// A move of the downloads to another place, to wait for.
  final Future<void>? Function()? pendingMove;

  /// Called when a pass stops (sizes measured again).
  final Future<void> Function()? afterPass;

  final Duration retryDelay;

  final progress = ValueNotifier<LightenProgress>(const LightenProgress());

  bool _running = false;
  bool _cancelled = false;
  Completer<void>? _wake;

  bool get isRunning => _running;

  /// Starts lightening [ids] (biggest first is best). Joins a pass under
  /// way.
  Future<void> start(List<String> ids) async {
    if (ids.isEmpty) return;
    final job = store.read();
    final left = [...?(job?['ids'] as List?)?.whereType<String>()];
    for (final id in ids) {
      if (!left.contains(id)) left.add(id);
    }
    await store.write({
      'ids': left,
      'done': job?['done'] is int ? job!['done'] : 0,
      'total': (job?['done'] is int ? job!['done'] as int : 0) + left.length,
      'saved': job?['saved'] is int ? job!['saved'] : 0,
    });
    _publish();
    _listen();
    unawaited(run());
  }

  bool _listening = false;

  void _listen() {
    if (_listening) return;
    _listening = true;
    ondeaNetwork.addListener(nudge);
  }

  /// Stops after the current piece; the songs left are forgotten.
  Future<void> cancel() async {
    _cancelled = true;
    _wake?.complete();
    _wake = null;
    final job = store.read();
    await store.write(null);
    progress.value = LightenProgress(
      savedBytes: job?['saved'] is int ? job!['saved'] as int : 0,
    );
  }

  /// Goes on with a pass left by a previous launch, in a while.
  void resumeSoon({Duration delay = const Duration(seconds: 40)}) {
    _publish();
    if (store.read() == null) return;
    _listen();
    Timer(delay, () => unawaited(run()));
  }

  /// The network changed: a waiting pass checks again.
  void nudge() {
    _wake?.complete();
    _wake = null;
  }

  void _publish({bool waiting = false}) {
    final job = store.read();
    if (job == null) {
      if (progress.value.active) {
        progress.value = LightenProgress(savedBytes: progress.value.savedBytes);
      }
      return;
    }
    final left = (job['ids'] as List?)?.length ?? 0;
    final done = job['done'] is int ? job['done'] as int : 0;
    progress.value = LightenProgress(
      active: true,
      waiting: waiting,
      done: done,
      total: done + left,
      savedBytes: job['saved'] is int ? job['saved'] as int : 0,
    );
  }

  Future<void> _waitForNetwork() async {
    _publish(waiting: true);
    final wake = _wake = Completer<void>();
    await Future.any([wake.future, Future<void>.delayed(retryDelay)]);
    if (identical(_wake, wake)) _wake = null;
  }

  /// Runs the pass to its end (or until cancelled).
  Future<void> run() async {
    if (_running) return;
    _running = true;
    _cancelled = false;
    try {
      while (!_cancelled) {
        final job = store.read();
        final ids = [...?(job?['ids'] as List?)?.whereType<String>()];
        if (job == null || ids.isEmpty) {
          if (job != null) {
            await store.write(null);
            progress.value = LightenProgress(
              savedBytes: job['saved'] is int ? job['saved'] as int : 0,
            );
          }
          break;
        }
        if (!mayRun()) {
          await _waitForNetwork();
          continue;
        }
        final moving = pendingMove?.call();
        if (moving != null) await moving;
        _publish();

        // The song playing waits for another one.
        String? playing;
        try {
          playing = playingId?.call();
        } catch (_) {}
        final index = ids.indexWhere((id) => id != playing);
        if (index == -1) {
          await _waitForNetwork();
          continue;
        }
        final id = ids[index];
        final saved = await lightenOne(id);
        if (_cancelled) break;
        final latest = store.read();
        if (latest == null) break;
        await store.write({
          'ids': [
            for (final other in (latest['ids'] as List? ?? const []))
              if (other != id) other,
          ],
          'done': (latest['done'] is int ? latest['done'] as int : 0) + 1,
          'total': latest['total'],
          'saved':
              (latest['saved'] is int ? latest['saved'] as int : 0) +
              (saved ?? 0),
        });
        _publish();
      }
    } catch (e, stackTrace) {
      logger.log('Lighten stopped', error: e, stackTrace: stackTrace);
    } finally {
      _running = false;
      final refresh = afterPass;
      if (refresh != null) {
        unawaited(Future(refresh).then((_) {}, onError: (Object _) {}));
      }
    }
  }

  /// Downloads [id] again, lighter. Returns the bytes saved, or null when
  /// the song was left as it was (already light, gone, no stream, failed).
  @visibleForTesting
  Future<int?> lightenOne(String id) async {
    if (isNotYoutubeSongId(id)) return null;
    final song = readSong(id);
    final path = song?['audioPath']?.toString();
    if (song == null || path == null || path.isEmpty) return null;
    if (song['isLocal'] == true) return null;
    final file = File(path);
    final part = File('$path.light.part');
    IOSink? sink;
    try {
      if (!await file.exists()) return null;
      final oldBytes = await file.length();
      final duration = song['duration'] is num
          ? (song['duration'] as num).toInt()
          : int.tryParse('${song['duration']}') ?? 0;
      final noted = song['audioBitrateKbps'];
      final entry = DownloadEntry(
        id: id,
        bytes: oldBytes,
        downloadedAt: DateTime.now(),
        durationSeconds: duration,
        bitrateKbps: noted is int ? noted : null,
      );
      if (lightenCandidates([entry]).isEmpty) return null;

      final stream = await fetch(id);
      if (stream == null || _cancelled) return null;
      final current = effectiveBitrateKbps(entry) ?? 0;
      if (stream.bitrateKbps >= current) return null;
      if (stream.totalBytes != null && stream.totalBytes! >= oldBytes) {
        return null;
      }

      sink = part.openWrite();
      var written = 0;
      await for (final chunk in stream.open().timeout(
        const Duration(minutes: 2),
      )) {
        if (_cancelled) throw const _Cancelled();
        written += chunk.length;
        if (written > oldBytes) throw StateError('not lighter');
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      final newBytes = await part.length();
      final complete =
          stream.totalBytes == null || stream.totalBytes == newBytes;
      if (!complete ||
          !isValidLighterFile(
            newBytes: newBytes,
            oldBytes: oldBytes,
            durationSeconds: duration,
          )) {
        await _delete(part);
        return null;
      }
      // Removed, or now playing, while downloading: left as it was.
      final still = readSong(id);
      String? playing;
      try {
        playing = playingId?.call();
      } catch (_) {}
      if (still == null || still['audioPath'] != path || playing == id) {
        await _delete(part);
        return null;
      }
      await part.rename(path);
      await updateSong(id, {
        'audioBitrateKbps': stream.bitrateKbps,
        'audioCodec': stream.codec,
      });
      return oldBytes - newBytes;
    } catch (e) {
      if (e is! _Cancelled) logger.log('Lighten: a song was skipped', error: e);
      try {
        await sink?.close();
      } catch (_) {}
      await _delete(part);
      return null;
    }
  }

  static Future<void> _delete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static Future<LightStream?> _fetchEconomyStream(String id) async {
    final stream = await ondeaWithAudioQuality(
      economyQuality,
      () => fetchBestAudioStream(id),
    );
    if (stream == null) return null;
    return LightStream(
      bitrateKbps: stream.bitrate.kiloBitsPerSecond.round(),
      codec: stream.audioCodec,
      totalBytes: stream.size.totalBytes,
      open: () => ytClient.videos.streamsClient.get(stream),
    );
  }

  static Future<void> _updateOfflineSong(
    String id,
    Map<String, dynamic> fields,
  ) async {
    final index = userOfflineSongs.value.indexWhere(
      (s) => s is Map && s['ytid'] == id,
    );
    if (index == -1) return;
    final updated = List.from(userOfflineSongs.value);
    updated[index] = {
      ...Map<String, dynamic>.from(updated[index] as Map),
      ...fields,
    };
    userOfflineSongs.value = updated;
    await addOrUpdateData<List>('userNoBackup', 'offlineSongs', updated);
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
