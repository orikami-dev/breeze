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
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lecteur/playback_device.dart';
import 'package:musify/ongaku/lecteur/playback_recovery.dart';
import 'package:musify/ongaku/lecteur/stream_resolve.dart';
import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';

/// Connects [PlaybackRecovery] to Musify's audio handler: errors while a
/// song plays come from the player's error stream, errors while a song
/// loads from Musify's `_handlePlaybackError` (one `Ondéa:` line).
class OndeaPlaybackRecovery {
  OndeaPlaybackRecovery._();

  static PlaybackRecovery? _recovery;

  /// Started with the sound (mobile). Elsewhere Musify's own handling stays.
  static void start(MusifyAudioHandler handler) {
    if (_recovery != null) return;
    // Breeze 3.1.1: equalizer available? TV or low RAM? (asked once)
    unawaited(BreezePlaybackDevice.start());
    final player = _HandlerPlayer(handler);
    final resolver = BreezeStreamResolver.instance;
    final recovery = PlaybackRecovery(
      player,
      notify: _notify,
      // Breeze 3.1.1: with the network type and the stream's format (no id,
      // no title, no URL), for the owner's exported logs or adb logcat.
      log: (message, [error]) => logger.log(
        '$message net=${resolver.networkName} '
        'stream=${resolver.streamOf(player.currentYtid) ?? 'none'} '
        'slow=${BreezePlaybackDevice.slow}',
        error: error,
      ),
    );
    _recovery = recovery;

    handler.audioPlayer.errorStream.listen((error) {
      // Errors of a song being loaded are Musify's (it retries a fresh URL
      // then reports through _handlePlaybackError); errors of our own
      // reload belong to it.
      if (handler.ondeaIsLoading || recovery.busy) return;
      unawaited(recovery.onPlaybackError(error));
    });
    handler.mediaItem
        .map((item) => item?.id)
        .distinct()
        .listen((_) => recovery.onSongChanged(player.currentKey));
    handler.audioPlayer.positionStream.listen((position) {
      if (handler.audioPlayer.playing) recovery.onProgress(position);
    });
  }

  /// Whether errors go through the recovery (mobile, once started).
  static bool get running => _recovery != null;

  /// Musify could not load a song. False when the recovery is not running
  /// (desktop), so Musify's own handling applies.
  static bool handleLoadFailure(Object? error) {
    final recovery = _recovery;
    if (recovery == null) return false;
    unawaited(recovery.onLoadFailed(error));
    return true;
  }

  static void _notify(RecoveryMessage message) {
    final overlay = NavigationManager.parentNavigatorKey.currentState?.overlay;
    if (overlay == null) return;
    final context = overlay.context;
    final strings = LecteurStrings.of(context);
    final text = switch (message.kind) {
      RecoveryMessageKind.skipped => strings.errorSkipped(message.title),
      RecoveryMessageKind.notPlayable => strings.errorNotPlayable(
        message.title,
      ),
      RecoveryMessageKind.stopped => strings.errorStopped,
      RecoveryMessageKind.stoppedSlow => strings.errorStoppedSlow,
      RecoveryMessageKind.retrying => strings.errorRetrying,
      RecoveryMessageKind.retryingRefused => strings.errorRetryingRefused,
      RecoveryMessageKind.stoppedRefused => strings.errorStoppedRefused,
    };
    showOndeaBanner(
      overlay,
      text,
      icon: switch (message.kind) {
        RecoveryMessageKind.skipped => Icons.skip_next_rounded,
        RecoveryMessageKind.retrying ||
        RecoveryMessageKind.retryingRefused => Icons.refresh_rounded,
        _ => Icons.error_outline_rounded,
      },
    );
  }
}

/// `Ondéa:` hook for `_handlePlaybackError` in Musify's audio handler.
bool ondeaHandlePlaybackError(Object? error) =>
    OndeaPlaybackRecovery.handleLoadFailure(error);

class _HandlerPlayer implements RecoveryPlayer {
  _HandlerPlayer(this.handler);

  final MusifyAudioHandler handler;

  Map? get _song => handler.currentSong;

  String? get currentYtid => _song?['ytid']?.toString();

  @override
  String? get currentKey {
    final song = _song;
    if (song == null) return null;
    return (song['queueEntryId'] ?? song['ytid'])?.toString();
  }

  @override
  String get currentTitle =>
      _song?['title']?.toString() ?? handler.mediaItem.valueOrNull?.title ?? '';

  @override
  Duration get position => handler.audioPlayer.position;

  @override
  bool get canRefreshStream {
    final song = _song;
    final ytid = song?['ytid']?.toString();
    if (song == null || ytid == null || ytid.isEmpty) return false;
    if (offlineMode.value || song['isLive'] == true) return false;
    // Files on the phone: a new URL would not help.
    return !isLocalSongId(ytid) && !isSongAlreadyOffline(ytid);
  }

  @override
  bool get canSkip =>
      handler.hasNext ||
      (repeatNotifier.value == AudioServiceRepeatMode.all &&
          (handler.queue.valueOrNull?.isNotEmpty ?? false)) ||
      (playNextSongAutomatically.value && !offlineMode.value);

  @override
  Future<bool> reloadWithFreshStream(Duration position) async {
    final song = _song;
    final key = currentKey;
    final ytid = song?['ytid']?.toString();
    if (song == null || ytid == null) return false;
    await invalidateSongStreamCache(ytid);
    // Breeze 3.1.1: as long as a lookup may take on this device (20 s
    // before; the lookup itself goes on and is shared).
    final limit =
        BreezeStreamResolver.instance.timeouts().hard +
        const Duration(seconds: 5);
    final url = await fetchSongStreamUrl(
      ytid,
      false,
    ).timeout(limit, onTimeout: () => null);
    if (url == null || url.isEmpty || currentKey != key) return false;
    final source = await handler.buildAudioSource(song, url, false);
    // The user moved on meanwhile: leave the player to the new song.
    if (source == null || currentKey != key || handler.ondeaIsLoading) {
      return false;
    }
    await handler.audioPlayer
        .setAudioSource(source, initialPosition: position)
        .timeout(const Duration(seconds: 30));
    unawaited(handler.audioPlayer.play().catchError((_) {}));
    return true;
  }

  @override
  Future<void> skipToNext() async {
    // At the end of the queue Musify only adds a similar song while the
    // player plays, which it no longer does after an error: add it here.
    if (!handler.hasNext &&
        repeatNotifier.value == AudioServiceRepeatMode.none &&
        playNextSongAutomatically.value &&
        !offlineMode.value) {
      final ytid = _song?['ytid']?.toString();
      if (ytid != null && !isLocalSongId(ytid)) {
        final known = <String>{
          for (final item in handler.queue.valueOrNull ?? const <MediaItem>[])
            if (item.extras?['ytid'] != null) item.extras!['ytid'].toString(),
        };
        final similar = await getSimilarSong(
          ytid,
          excludedYtIds: known,
        ).timeout(const Duration(seconds: 10), onTimeout: () => null);
        if (similar != null) await handler.addToQueue(similar);
      }
    }
    await handler.skipToNext();
  }

  @override
  Future<void> stop() => handler.stop();

  @override
  Future<void> retryCurrent() async {
    final index = handler.currentQueueIndex;
    if (index < 0) return;
    await handler.skipToQueueItem(index);
  }

  @override
  LoadFailureKind failureKind(Object? error) {
    final ytid = _song?['ytid']?.toString();
    return breezeLoadFailureKind(
      error,
      BreezeStreamResolver.instance.failureOf(ytid),
    );
  }
}

/// Breeze 3.1.1: what a failure of the current song means for the
/// recovery: the stream lookup's own verdict when there is a recent one,
/// else what Musify's error says (a time limit is « slow », a connection
/// error « network », anything else « unplayable » as before).
LoadFailureKind breezeLoadFailureKind(Object? error, ResolveFailure? lookup) {
  if (lookup != null) {
    return switch (lookup.kind) {
      ResolveFailureKind.slow => LoadFailureKind.slow,
      ResolveFailureKind.network => LoadFailureKind.network,
      ResolveFailureKind.blocked => LoadFailureKind.refused,
      ResolveFailureKind.unplayable => LoadFailureKind.unplayable,
    };
  }
  if (error is TimeoutException) return LoadFailureKind.slow;
  final text = '$error';
  if (text.contains('TimeoutException') || text.contains('timed out')) {
    return LoadFailureKind.slow;
  }
  if (text.contains('SocketException') ||
      text.contains('ClientException') ||
      text.contains('HttpException') ||
      text.contains('HandshakeException') ||
      text.contains('Connection') ||
      text.contains('Network')) {
    return LoadFailureKind.network;
  }
  return LoadFailureKind.unplayable;
}
