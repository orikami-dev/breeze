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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/storage/optimiser/optimiser_service.dart';
import 'package:musify/ongaku/storage/smart_downloads.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';

bool _started = false;

/// Starts Ondéa's storage: the listening cache (filled with songs heard on
/// Wi-Fi), the downloads left by a previous launch, smart downloads.
/// Called once from `main.dart`, after the audio handler exists.
Future<void> ondeaStartStorage(MusifyAudioHandler handler) async {
  if (_started) return;
  _started = true;
  try {
    watchNetwork();
    final storage = OndeaStorage.instance;
    await storage.init();
    storage.currentSongId = () =>
        handler.mediaItem.valueOrNull?.extras?['ytid']?.toString();
    _ListenWatcher(handler).start();
    _smoothDownloads(handler, storage);

    ondeaCacheMaxBytes.addListener(() {
      final playing = storage.currentSongId?.call();
      unawaited(
        storage.listenCache?.enforce(
          ondeaCacheMaxBytes.value,
          keep: {?playing},
        ),
      );
      SmartDownloads.schedule(delay: const Duration(seconds: 5));
    });
    ondeaSmartDownloads.addListener(() {
      if (ondeaSmartDownloads.value) {
        SmartDownloads.schedule(delay: const Duration(seconds: 2));
      }
    });
    userLikedSongsList.addListener(() {
      if (ondeaSmartDownloads.value) SmartDownloads.schedule();
    });
    ondeaNetwork.addListener(() {
      if (ondeaOnFreeNetwork) SmartDownloads.schedule();
    });
    offlineMode.addListener(() {
      if (!offlineMode.value) _resumeSoon();
    });

    _resumeSoon(delay: const Duration(seconds: 8));
    SmartDownloads.schedule(delay: const Duration(seconds: 45));
    // Breeze 2.2 « Optimiser »: plays of downloads, the daily cleanup, the
    // size cap and an unfinished « Alléger les téléchargements ».
    StorageOptimiser.instance.start(handler.mediaItem);
  } catch (e, stackTrace) {
    logger.log('Storage could not start', error: e, stackTrace: stackTrace);
  }
}

/// Breeze 2.3: fewer downloads at once while a song streams, on mobile
/// data or with the data saver (see `downloadConcurrency`); the list of
/// downloads is written when the app goes to the background or closes.
void _smoothDownloads(MusifyAudioHandler handler, OndeaStorage storage) {
  storage.streamingNow = () {
    if (!handler.audioPlayer.playing) return false;
    final id = storage.currentSongId?.call();
    if (id == null || isSongAlreadyOffline(id) || isLocalSongId(id)) {
      return false;
    }
    return !(storage.listenCache?.contains(id) ?? false);
  };
  final slots = storage.slots;
  handler.audioPlayer.playingStream.distinct().listen(
    (_) => slots.capacityChanged(),
  );
  ondeaNetwork.addListener(slots.capacityChanged);
  ondeaDataSaver.addListener(slots.capacityChanged);
  AppLifecycleListener(
    onPause: () => unawaited(storage.flushDownloads()),
    onHide: () => unawaited(storage.flushDownloads()),
    onDetach: () => unawaited(storage.flushDownloads()),
  );
}

Timer? _resumeTimer;

void _resumeSoon({Duration delay = const Duration(seconds: 3)}) {
  _resumeTimer?.cancel();
  _resumeTimer = Timer(delay, () => unawaited(_resumeDownloads()));
}

/// Downloads cut short last time (app closed or killed, phone restarted)
/// start again, each song once.
Future<void> _resumeDownloads() async {
  final tracker = OndeaStorage.instance.tracker;
  if (tracker == null || offlineMode.value) return;
  final started = await tracker.resume(
    download: (song) => song['smart'] == true
        ? runAsSmartDownload(() => makeSongOffline(song))
        : makeSongOffline(song),
    isDone: isSongAlreadyOffline,
    canContinue: () => !offlineMode.value,
    onPlaylistDone: offlinePlaylistService.checkAndAutoMarkOffline,
  );
  if (started > 0) {
    logger.log('Resumed $started downloads');
    unawaited(OndeaStorage.instance.refresh());
  }
}

/// Watches playback: a cached song counts one more listen when it starts;
/// a streamed song heard for 30 seconds (or half of it) is kept in the
/// listening cache, one at a time, on Wi-Fi.
class _ListenWatcher {
  _ListenWatcher(this.handler);

  final MusifyAudioHandler handler;
  String? _current;
  bool _queued = false;
  Future<void> _fillChain = Future.value();

  static const _check = Duration(seconds: 10);
  static const _enough = Duration(seconds: 30);

  void start() {
    handler.mediaItem.listen(_onItem);
    Timer.periodic(_check, (_) => _checkProgress());
  }

  void _onItem(MediaItem? item) {
    final id = item?.extras?['ytid']?.toString();
    if (id == _current) return;
    _current = id;
    _queued = false;
    if (id != null) {
      unawaited(OndeaStorage.instance.listenCache?.recordPlay(id));
    }
  }

  void _checkProgress() {
    final item = handler.mediaItem.valueOrNull;
    final id = item?.extras?['ytid']?.toString();
    if (item == null || id == null || id != _current || _queued) return;
    final player = handler.audioPlayer;
    if (!player.playing) return;
    final position = player.position;
    final duration = player.duration;
    final heard =
        position >= _enough ||
        (duration != null &&
            duration > Duration.zero &&
            position * 2 >= duration);
    if (!heard) return;
    _queued = true;
    final song = mediaItemToMap(item);
    _fillChain = _fillChain.then(
      (_) => OndeaStorage.instance.fillListenCache(song).then((_) {}),
    );
  }
}
