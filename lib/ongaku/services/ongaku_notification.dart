/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/android/android_bridge.dart';
import 'package:musify/ongaku/l10n/android_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/montre/montre_actions.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';

/// Media buttons of the notification, the lock screen and Android Auto's
/// player: J'aime, previous, play, next, Aléatoire, Répéter, Enchaînement.
///
/// audio_service puts the three standard buttons (previous, play, next) in
/// the notification itself; the others are media session actions. Android
/// 13+ media controls show the first two of them beside the standard ones
/// (J'aime and Aléatoire), Android Auto shows them all, in this order.
/// Android 12 and older only draw the standard buttons: audio_service 0.18
/// leaves custom actions out of the notification there.
///
/// The collapsed notification (Android 12 and older) keeps previous, play
/// and next: indexes among the standard buttons, the only ones it holds.
const ongakuCompactActionIndices = [0, 1, 2];

/// Custom action names (also sent by the home screen widget's like button).
const ongakuLikeAction = 'ongakuStar';
const ongakuShuffleAction = 'ongakuShuffle';
const ongakuRepeatAction = 'ongakuRepeat';
const _crossfadeAction = 'ongakuCrossfade';

/// The Enchaînement setting to come back to when it is switched on again.
CrossfadeMode _lastCrossfade = CrossfadeMode.auto;

/// Whether the song (or radio station) is in the user's likes.
bool ongakuIsLiked(Map? song) {
  final id = song?['ytid']?.toString();
  if (id == null) return false;
  return song?['isLive'] == true
      ? isRadioStationLiked(id)
      : isSongAlreadyLiked(id);
}

/// Repeat button: off, all, one, off...
AudioServiceRepeatMode nextRepeatMode(AudioServiceRepeatMode mode) =>
    switch (mode) {
      AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => AudioServiceRepeatMode.one,
      AudioServiceRepeatMode.one => AudioServiceRepeatMode.none,
    };

/// Replaces upstream's button list. [hasMultipleTracks] keeps upstream's
/// rewind / fast-forward fallback for single songs. [currentSong] comes
/// from the handler itself: the global `audioHandler` is not assigned yet
/// while the handler is being constructed.
List<MediaControl> ongakuControls({
  required bool playing,
  required bool hasMultipleTracks,
  Map? currentSong,
}) {
  final strings = AndroidStrings.forLanguage(languageSetting.languageCode);
  final liked = ongakuIsLiked(currentSong);
  final shuffled = shuffleNotifier.value;
  final repeat = repeatNotifier.value;
  // Breeze 3.0: a live radio keeps J'aime only (lib/ongaku/montre/).
  final queueActions = breezeSessionQueueActions(currentSong);
  return [
    MediaControl.custom(
      androidIcon: liked
          ? 'drawable/ic_breeze_action_like'
          : 'drawable/ic_breeze_action_like_off',
      label: liked ? strings.unlike : strings.like,
      name: ongakuLikeAction,
    ),
    if (hasMultipleTracks) MediaControl.skipToPrevious else MediaControl.rewind,
    if (playing) MediaControl.pause else MediaControl.play,
    if (hasMultipleTracks)
      MediaControl.skipToNext
    else
      MediaControl.fastForward,
    if (queueActions) ...[
      MediaControl.custom(
        androidIcon: shuffled
            ? 'drawable/ic_breeze_action_shuffle'
            : 'drawable/ic_breeze_action_shuffle_off',
        label: shuffled ? strings.shuffleOn : strings.shuffleOff,
        name: ongakuShuffleAction,
      ),
      MediaControl.custom(
        androidIcon: switch (repeat) {
          AudioServiceRepeatMode.none => 'drawable/ic_breeze_action_repeat_off',
          AudioServiceRepeatMode.one => 'drawable/ic_breeze_action_repeat_one',
          _ => 'drawable/ic_breeze_action_repeat',
        },
        label: switch (repeat) {
          AudioServiceRepeatMode.none => strings.repeatOff,
          AudioServiceRepeatMode.one => strings.repeatOne,
          _ => strings.repeatAll,
        },
        name: ongakuRepeatAction,
      ),
      MediaControl.custom(
        androidIcon: crossfadeMode.value == CrossfadeMode.off
            ? 'drawable/ic_breeze_action_crossfade_off'
            : 'drawable/ic_breeze_action_crossfade',
        label: OngakuStrings.forLanguage(languageSetting.languageCode)
            .crossfade,
        name: _crossfadeAction,
      ),
    ],
  ];
}

/// Handles the custom buttons. Returns false for any other action.
Future<bool> ongakuCustomAction(String name) async {
  switch (name) {
    case ongakuLikeAction:
      final song = audioHandler.currentSong;
      final id = song?['ytid']?.toString();
      if (song == null || id == null) return true;
      if (song['isLive'] == true) {
        await (isRadioStationLiked(id)
            ? removeRadioStationFromLiked(id)
            : addRadioStationToLiked(id));
      } else {
        await updateSongLikeStatus(
          id,
          !isSongAlreadyLiked(id),
          songData: Map<String, dynamic>.from(song),
        );
      }
      return true;
    case ongakuShuffleAction:
      await audioHandler.setShuffleMode(
        shuffleNotifier.value
            ? AudioServiceShuffleMode.none
            : AudioServiceShuffleMode.all,
      );
      return true;
    case ongakuRepeatAction:
      await audioHandler.setRepeatMode(nextRepeatMode(repeatNotifier.value));
      return true;
    case _crossfadeAction:
      final mode = crossfadeMode.value;
      if (mode == CrossfadeMode.off) {
        crossfadeMode.value = _lastCrossfade;
      } else {
        _lastCrossfade = mode;
        crossfadeMode.value = CrossfadeMode.off;
      }
      return true;
  }
  return false;
}

/// Redraws the buttons when the like, shuffle or repeat state changes,
/// since upstream only republishes the playback state when playback
/// changes. Also starts the Android widgets, tile and car connection.
void ongakuWatchNotificationState() {
  void refresh() {
    final state = audioHandler.playbackState.valueOrNull;
    if (state == null || audioHandler.mediaItem.valueOrNull == null) return;
    audioHandler.playbackState.add(
      state.copyWith(
        controls: ongakuControls(
          playing: state.playing,
          hasMultipleTracks: (audioHandler.queue.valueOrNull?.length ?? 0) > 1,
          currentSong: audioHandler.currentSong,
        ),
      ),
    );
  }

  Listenable.merge([
    userLikedSongsList,
    userLikedRadioStations,
    shuffleNotifier,
    repeatNotifier,
    crossfadeMode,
  ]).addListener(refresh);
  audioHandler.mediaItem.listen((_) => refresh());
  unawaited(ongakuStartAndroidBridge());
}
