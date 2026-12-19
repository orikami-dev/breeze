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
import 'package:musify/ongaku/android/widget_glass.dart';
import 'package:musify/ongaku/android/widget_settings.dart';
import 'package:musify/ongaku/android/widget_shortcuts.dart';
import 'package:musify/ongaku/bulle/bulle_binding.dart'; // Breeze 2.4
import 'package:musify/ongaku/casque/casque_binding.dart'; // Breeze 3.1
import 'package:musify/ongaku/routines/routine_runner.dart'; // Breeze 2.5
import 'package:musify/ongaku/services/ongaku_notification.dart'
    show ongakuIsLiked;
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations, userLikedSongsList;
import 'package:musify/services/settings_manager.dart'
    show primaryColorSetting, usePureBlackColor;
import 'package:musify/theme/app_themes.dart' show themeMode;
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
/// connection can resume playback, and what the tile or the « Raccourcis »
/// widget asked while the app was closed is honoured.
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
  unawaited(_takeLaunchAction());
  OngakuAndroid.onLaunchAction(() => unawaited(_takeLaunchAction()));
  AppLifecycleListener(onResume: () => unawaited(_takeLaunchAction()));
  // Breeze 3.1.1: a TV has no home screen widget or shortcut, no Quick
  // Settings, no car and no lock screen: none of them is started there
  // (no artwork file nor palette per song, no car connection query).
  await BreezeTv.detect();
  if (BreezeTv.active.value) return;
  _NowPlayingPublisher().start();
  _watchCar();
  breezeStartBulle(); // Breeze 2.4: lyrics outside the app (lib/ongaku/bulle/)
  breezeStartRoutineShortcuts(); // Breeze 2.5: playlist app shortcuts
}

Future<void> _takeLaunchAction() async {
  try {
    final action = await OngakuAndroid.takeLaunchAction();
    if (action == null) return;
    if (action == 'play') {
      if (!audioHandler.playbackState.value.playing) await audioHandler.play();
      return;
    }
    // Breeze 3.1: « Touchez pour lancer la lecture » after a Bluetooth
    // connection (PlaybackStart.kt): the connected device's rule.
    if (action == 'connect') {
      await BreezeCasque.playForConnected(audioHandler.play);
      return;
    }
    // Breeze 2.5: breeze:// links and « play from search » (routines/).
    if (await breezeRunLaunchLink(action)) return;
    // Breeze 2.3: the « Raccourcis » widget.
    await breezeRunWidgetShortcut(action);
  } catch (error) {
    logger.log('Launch action failed', error: error);
  }
}

bool? _carConnected;

/// Breeze 2.4: true while Android Auto (or car mode) is connected, for the
/// lock screen lyrics, which leave the car's metadata alone.
final breezeCarConnected = ValueNotifier<bool>(false);

void _watchCar() {
  OngakuAndroid.carConnected.listen(
    (connected) {
      final wasConnected = _carConnected;
      _carConnected = connected;
      breezeCarConnected.value = connected;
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

/// What the widgets show of the player at one moment. Pure, so the
/// payload is tested without a player (test/breeze_widgets_test.dart).
NowPlayingSnapshot breezeWidgetSnapshot({
  required MediaItem? item,
  required PlaybackState? state,
  required Map? song,
  required String artPath,
  required bool liked,
  required bool resumable,
  required WidgetStyle? style,
  required DateTime now,
}) {
  final live = song?['isLive'] == true || item?.extras?['isLive'] == true;
  final playing = state?.playing ?? false;
  var position = state?.updatePosition ?? Duration.zero;
  if (state != null && playing) {
    // audio_service's own rule: the position goes on from its update time.
    final since = now.difference(state.updateTime);
    if (!since.isNegative) position += since * state.speed;
  }
  final duration = live ? Duration.zero : (item?.duration ?? Duration.zero);
  var positionMs = position.inMilliseconds;
  if (positionMs < 0 || live) positionMs = 0;
  if (duration > Duration.zero && positionMs > duration.inMilliseconds) {
    positionMs = duration.inMilliseconds;
  }
  return NowPlayingSnapshot(
    hasItem: item != null,
    title: item?.title ?? '',
    artist: item?.artist ?? '',
    artPath: artPath,
    playing: playing,
    liked: liked,
    live: live,
    active: state != null && state.processingState != AudioProcessingState.idle,
    resumable: item == null && resumable,
    positionMs: positionMs,
    durationMs: duration.inMilliseconds,
    speed: state?.speed ?? 1,
    sentAtMs: now.millisecondsSinceEpoch,
    style: style,
  );
}

/// The widgets' colours for the app's settings and the song's artwork
/// ([artwork]: null when nothing plays).
WidgetStyle breezeWidgetStyleNow(ArtworkPalette? artwork) => widgetStyle(
  palette: ongakuPalette.value,
  mode: themeMode,
  accentSetting: primaryColorSetting,
  oled: usePureBlackColor.value,
  artwork: breezeWidgetTint.value ? artwork : null,
  transparency: breezeWidgetTransparency.value,
);

/// Sends the current song, artwork file and colours, play state, position
/// and like to the widgets and the tile. Only when something changes: a
/// new song, play or pause, a seek, a like, the theme; never on a timer.
class _NowPlayingPublisher {
  Timer? _debounce;
  NowPlayingSnapshot? _last;
  int _generation = 0;
  String? _artUrl;
  String _artPath = '';

  void start() {
    audioHandler.mediaItem.listen((_) => _schedule());
    audioHandler.playbackState
        .map((state) => (state.playing, state.processingState, state.speed))
        .distinct()
        .listen((_) => _schedule());
    // A seek: the position no longer follows from the last one sent.
    audioHandler.playbackState.listen(_onPosition);
    Listenable.merge([
      userLikedSongsList,
      userLikedRadioStations,
      // Breeze 2.3: the widgets' colours follow the theme and their
      // settings.
      ongakuPalette,
      usePureBlackColor,
      breezeWidgetTint,
      breezeWidgetTransparency,
    ]).addListener(_schedule);
    // Clair ou sombre, Couleur: read again when the app leaves the screen
    // (when the home screen shows).
    AppLifecycleListener(onHide: _schedule);
    _schedule();
  }

  void _onPosition(PlaybackState state) {
    final last = _last;
    if (last == null || !last.hasItem || last.live) return;
    final now = DateTime.now();
    var position = state.updatePosition;
    if (state.playing) {
      final since = now.difference(state.updateTime);
      if (!since.isNegative) position += since * state.speed;
    }
    final expected = last.positionAt(now.millisecondsSinceEpoch);
    if ((expected - position.inMilliseconds).abs() > 1500) _schedule();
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
    final artUri = item?.artUri;
    final palette = artUri == null || !breezeWidgetTint.value
        ? null
        : await paletteForArtwork(artUri);
    if (generation != _generation) return;

    var resumable = false;
    if (item == null) {
      try {
        resumable = audioHandler.latestResumableSong() != null;
      } catch (_) {}
    }
    final snapshot = breezeWidgetSnapshot(
      item: item,
      state: state,
      song: song,
      artPath: artPath,
      liked: ongakuIsLiked(song),
      resumable: resumable,
      style: breezeWidgetStyleNow(item == null ? null : palette),
      now: DateTime.now(),
    );
    final last = _last;
    if (last != null && last.showsSameAs(snapshot)) return;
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
