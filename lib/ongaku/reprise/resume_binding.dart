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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/reprise/resume_controller.dart';
import 'package:musify/ongaku/reprise/resume_settings.dart';
import 'package:musify/ongaku/reprise/resume_store.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/utilities/listening_stats_utils.dart';
import 'package:musify/utilities/media_duration.dart';
import 'package:musify/utilities/platform_utils.dart';

/// Breeze 2.1: « Reprendre la lecture » wired to Musify's audio handler.
/// Three `// Breeze 2.1:` hooks call it: [attach] in the handler's
/// constructor, [beforePlay] in `play()`, [playIfRestored] in
/// `playResumableSong` (the car's and the system's "recent" item).
class OndeaResume {
  OndeaResume._();

  static ResumeController? _controller;

  /// The controller following the player (null on desktop and in tests).
  static ResumeController? get controller => _controller;

  /// Puts the last session back (paused) and keeps the current one.
  /// Phones only, and only once the app's Hive boxes are open.
  static void attach(MusifyAudioHandler handler) {
    if (_controller != null || !isMobilePlatform) return;
    if (!Hive.isBoxOpen('settings')) return;
    final controller = ResumeController(
      _HandlerHost(handler),
      HiveResumeStore(),
      enabled: ondeaResumeEnabled,
      log: (message, [error]) => logger.log(message, error: error),
    );
    _controller = controller;
    // The song loads (paused, at its position) only with the app on
    // screen: a start by the system (media controls asking for the recent
    // song, a headphone button) does not fetch anything before a play.
    unawaited(controller.start(loadNow: _onScreen()));
    _handler = handler;
    // Breeze 3.0: one listener for the app's life; it follows the
    // controller of the moment (a new one after a profile switch).
    _lifecycle ??= AppLifecycleListener(
      onStateChange: (state) {
        final controller = _controller;
        if (controller == null) return;
        switch (state) {
          case AppLifecycleState.resumed:
            unawaited(controller.ready.then((_) => controller.prepare()));
          case AppLifecycleState.hidden ||
              AppLifecycleState.paused ||
              AppLifecycleState.detached:
            unawaited(controller.flush());
          case AppLifecycleState.inactive:
            break;
        }
      },
    );
  }

  static MusifyAudioHandler? _handler;
  static AppLifecycleListener? _lifecycle;

  /// Breeze 3.0 « Profils »: before a switch, the session of the profile
  /// in use is written and the controller stops following the player
  /// (clearing the queue must not become that profile's resume point).
  static Future<void> detachForSwitch() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.flush();
    } catch (_) {}
    controller.dispose();
    _controller = null;
  }

  /// Breeze 3.0 « Profils »: after a switch, the next profile's last
  /// session is put back (paused), as at the app's start.
  static void reattachAfterSwitch() {
    final handler = _handler;
    if (handler != null && _controller == null) attach(handler);
  }

  static bool _onScreen() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// `play()` hook: true when the play was handled here.
  static Future<bool> beforePlay() async {
    final controller = _controller;
    if (controller == null) return false;
    return controller.beforePlay();
  }

  /// `playResumableSong` hook: a play of the session's song (the "recent"
  /// item of Android's media controls or of the car) continues it where it
  /// stopped, with its queue, instead of starting it over alone.
  static Future<bool> playIfRestored(
    MusifyAudioHandler handler,
    Map song,
  ) async {
    final controller = _controller;
    if (controller == null) return false;
    try {
      await controller.ready.timeout(controller.readTimeout);
    } catch (_) {
      return false;
    }
    if (!controller.isPendingSong(song)) return false;
    await handler.play();
    return true;
  }
}

class _HandlerHost implements ResumeHost {
  _HandlerHost(this.handler);

  final MusifyAudioHandler handler;

  @override
  List<Map> get queue => handler.browserQueue;

  @override
  List<Map> get originalQueue => handler.ondeaOriginalQueue;

  @override
  int get queueIndex => handler.currentQueueIndex;

  @override
  MediaItem? get currentItem => handler.mediaItem.valueOrNull;

  @override
  Stream<MediaItem?> get itemChanges => handler.mediaItem;

  @override
  Stream<List<Map>> get queueChanges => handler.queueAsMapStream;

  @override
  Stream<bool> get playingChanges => handler.audioPlayer.playingStream;

  @override
  Stream<Duration> get positionChanges => handler.audioPlayer.positionStream;

  @override
  Duration get position => handler.audioPlayer.position;

  @override
  bool get playing => handler.audioPlayer.playing;

  @override
  bool get holdsCurrentSong {
    final player = handler.audioPlayer;
    if (player.audioSource == null ||
        player.processingState == ProcessingState.idle) {
      return false;
    }
    final tag = player.sequenceState.currentSource?.tag;
    final ytid = currentItem?.extras?['ytid'];
    return tag is MediaItem && ytid != null && tag.extras?['ytid'] == ytid;
  }

  @override
  void restoreQueue(
    List<Map<String, dynamic>> songs,
    List<Map<String, dynamic>> original,
    int index,
  ) => handler.ondeaRestoreQueue(songs, original, index);

  @override
  Future<bool> loadPaused(Duration position) async {
    final loaded = await handler.ondeaLoadPaused(position);
    if (loaded) _keepPlayCount(position);
    return loaded;
  }

  /// A song stopped past the point where it counts as played was counted
  /// before the restart: going on with it does not count it again.
  void _keepPlayCount(Duration position) {
    final song = handler.currentSong;
    final ytid = song?['ytid']?.toString();
    if (song == null || ytid == null) return;
    final duration =
        handler.audioPlayer.duration ?? readMediaDuration(song['duration']);
    if (position >= qualifiedPlaybackThreshold(duration)) {
      listeningStatsService.ondeaMarkSessionCounted(ytid);
    }
  }

  @override
  Future<void> playFromQueue(int index) => handler.skipToQueueItem(index);
}
