/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: ties [BulleController] to the player, the app's lifecycle,
/// Android Auto and the settings. Started by the Android bridge
/// (lib/ongaku/android/android_bridge.dart). With both options off it
/// listens to the two settings only.
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/android/android_bridge.dart'
    show breezeCarConnected;
import 'package:musify/ongaku/bulle/bulle_controller.dart';
import 'package:musify/ongaku/bulle/bulle_permission.dart';
import 'package:musify/ongaku/bulle/bulle_settings.dart';
import 'package:musify/ongaku/bulle/bulle_settings_rows.dart'
    show breezeBulleChannel;
import 'package:musify/ongaku/bulle/lyric_follower.dart';
import 'package:musify/ongaku/l10n/bulle_strings.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart' show OndeaPlayerRoute;
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart'
    show openOngakuNowPlaying;
import 'package:musify/services/router_service.dart' show NavigationManager;
import 'package:musify/services/settings_manager.dart' show languageSetting;

bool _started = false;

/// The player's clock as the lyrics follow it.
BulleClock bulleClockOf(PlaybackState state) => BulleClock(
  playing: state.playing,
  position: state.updatePosition,
  updateTime: state.updateTime,
  speed: state.speed,
);

/// Something is loaded (the bubble and the lock line go when it stops).
bool bulleActive(PlaybackState state) =>
    state.processingState != AudioProcessingState.idle &&
    state.processingState != AudioProcessingState.error;

void breezeStartBulle() {
  if (_started) return;
  _started = true;
  final channel = breezeBulleChannel;
  final controller = BulleController(
    channel: channel,
    lyricsFor: fetchTimedLyrics,
    floating: breezeFloatingLyrics,
    lockScreen: breezeLockScreenLyrics,
    size: breezeFloatingLyricsSize,
    labels: () {
      final strings = BulleStrings.forLanguage(languageSetting.languageCode);
      return {'close': strings.close, 'open': strings.openPlayer};
    },
  );
  channel.listen(
    onClosed: controller.bubbleClosed,
    onOpenPlayer: () => unawaited(_openPlayer()),
  );

  StreamSubscription<MediaItem?>? items;
  StreamSubscription<PlaybackState>? states;
  void sync() {
    final wanted = breezeFloatingLyrics.value || breezeLockScreenLyrics.value;
    if (wanted && items == null) {
      items = audioHandler.mediaItem.listen(controller.setItem);
      states = audioHandler.playbackState.listen(
        (state) => controller.setPlayback(
          bulleClockOf(state),
          active: bulleActive(state),
        ),
      );
    } else if (!wanted && items != null) {
      unawaited(items!.cancel());
      unawaited(states!.cancel());
      items = null;
      states = null;
    }
    controller.settingsChanged();
  }

  Listenable.merge([
    breezeFloatingLyrics,
    breezeLockScreenLyrics,
    breezeFloatingLyricsSize,
  ]).addListener(sync);

  bool onScreen(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
  controller
    ..setForeground(onScreen(WidgetsBinding.instance.lifecycleState))
    ..setCarConnected(breezeCarConnected.value);
  breezeCarConnected.addListener(
    () => controller.setCarConnected(breezeCarConnected.value),
  );
  AppLifecycleListener(
    onStateChange: (state) => controller.setForeground(onScreen(state)),
    // The permission may have been taken back in Android's settings.
    onResume: () => unawaited(
      breezeCheckFloatingLyricsAllowed(
        setting: breezeFloatingLyrics,
        channel: channel,
      ),
    ),
  );
  unawaited(
    breezeCheckFloatingLyricsAllowed(
      setting: breezeFloatingLyrics,
      channel: channel,
    ),
  );
  sync();
}

/// The bubble's open button: the app comes to the front (Android starts
/// it), then the player opens unless it already shows.
Future<void> _openPlayer() async {
  for (var i = 0; i < 40; i++) {
    final context = NavigationManager.parentNavigatorKey.currentContext;
    if (context != null && context.mounted) {
      Route<dynamic>? top;
      Navigator.of(context, rootNavigator: true).popUntil((route) {
        top = route;
        return true;
      });
      if (top is OndeaPlayerRoute) return;
      unawaited(
        openOngakuNowPlaying(context).catchError((Object error) {
          logger.log('Bubble: player did not open', error: error);
        }),
      );
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}
