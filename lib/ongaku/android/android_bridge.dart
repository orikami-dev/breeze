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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/android/car_art.dart';
import 'package:musify/ongaku/services/ongaku_notification.dart'
    show ongakuIsLiked;
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations, userLikedSongsList;
import 'package:ongaku_android/ongaku_android.dart';

const _resumeOnCarKey = 'ondeaResumeOnCar';

/// "Reprendre la lecture au branchement": play when Android Auto connects.
/// Off by default.
final resumeOnCarConnect = ValueNotifier<bool>(_readResumeOnCar());

bool _readResumeOnCar() {
  try {
    return Hive.box('settings').get(_resumeOnCarKey, defaultValue: false) ==
        true;
  } catch (_) {
    return false;
  }
}

void setResumeOnCarConnect(bool value) {
  resumeOnCarConnect.value = value;
  try {
    unawaited(Hive.box('settings').put(_resumeOnCarKey, value));
  } catch (_) {
    // Settings box closed (tests): the value still holds for this run.
  }
}

bool _started = false;

/// Starts the Android integrations once the audio service runs: the home
/// screen widgets and the Quick Settings tile follow the player, the car
/// connection can resume playback, and a play asked by the tile while the
/// app was closed is honoured.
Future<void> ongakuStartAndroidBridge() async {
  if (_started || !Platform.isAndroid) return;
  _started = true;
  try {
    androidPackageName = await OngakuAndroid.packageName();
  } catch (error) {
    // Plugin missing (another platform build): car artwork uses the
    // release package name.
    logger.log('Android bridge unavailable', error: error);
    return;
  }
  _NowPlayingPublisher().start();
  _watchCar();
  unawaited(_takeLaunchAction());
  OngakuAndroid.onLaunchAction(() => unawaited(_takeLaunchAction()));
  AppLifecycleListener(onResume: () => unawaited(_takeLaunchAction()));
}

Future<void> _takeLaunchAction() async {
  try {
    final action = await OngakuAndroid.takeLaunchAction();
    if (action == 'play' && !audioHandler.playbackState.value.playing) {
      await audioHandler.play();
    }
  } catch (error) {
    logger.log('Tile action failed', error: error);
  }
}

bool? _carConnected;

void _watchCar() {
  OngakuAndroid.carConnected.listen(
    (connected) {
      final wasConnected = _carConnected;
      _carConnected = connected;
      if (connected && wasConnected != true && resumeOnCarConnect.value) {
        unawaited(_resumeInCar());
      }
    },
    onError: (Object error) =>
        logger.log('Car connection watch failed', error: error),
  );
}

/// Waits for the car's audio to settle, then resumes (or starts the last
/// song) unless something already plays.
Future<void> _resumeInCar() async {
  await Future<void>.delayed(const Duration(seconds: 2));
  if (_carConnected != true) return;
  if (audioHandler.playbackState.value.playing) return;
  try {
    await audioHandler.play();
  } catch (error) {
    logger.log('Resume in the car failed', error: error);
  }
}

/// Sends the current song, artwork file, play state and like to the
/// widgets and the tile.
class _NowPlayingPublisher {
  Timer? _debounce;
  NowPlayingSnapshot? _last;
  int _generation = 0;
  String? _artUrl;
  String _artPath = '';

  void start() {
    audioHandler.mediaItem.listen((_) => _schedule());
    audioHandler.playbackState
        .map((state) => (state.playing, state.processingState))
        .distinct()
        .listen((_) => _schedule());
    Listenable.merge([userLikedSongsList, userLikedRadioStations])
        .addListener(_schedule);
    _schedule();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _publish);
  }

  Future<void> _publish() async {
    final generation = ++_generation;
    final item = audioHandler.mediaItem.valueOrNull;
    final state = audioHandler.playbackState.valueOrNull;
    final song = audioHandler.currentSong;
    final artPath = await _artworkFile(item?.artUri);
    if (generation != _generation) return;

    final snapshot = NowPlayingSnapshot(
      hasItem: item != null,
      title: item?.title ?? '',
      artist: item?.artist ?? '',
      artPath: artPath,
      playing: state?.playing ?? false,
      liked: ongakuIsLiked(song),
      live: song?['isLive'] == true || item?.extras?['isLive'] == true,
      active:
          state != null && state.processingState != AudioProcessingState.idle,
    );
    if (snapshot == _last) return;
    _last = snapshot;
    try {
      await OngakuAndroid.updateNowPlaying(snapshot);
    } catch (error) {
      logger.log('Widget update failed', error: error);
    }
  }

  /// A local file for the artwork: the file itself, or audio_service's
  /// cached download (the same one the notification shows).
  Future<String> _artworkFile(Uri? art) async {
    if (art == null) return '';
    if (art.scheme == 'file') return art.toFilePath();
    if (art.scheme != 'https' && art.scheme != 'http') return '';
    final url = art.toString();
    if (url == _artUrl) return _artPath;
    try {
      final file = await AudioService.cacheManager
          .getSingleFile(url)
          .timeout(const Duration(seconds: 15));
      _artUrl = url;
      _artPath = file.path;
      return _artPath;
    } catch (_) {
      // Offline or no artwork: the widget shows its placeholder.
      return '';
    }
  }
}
