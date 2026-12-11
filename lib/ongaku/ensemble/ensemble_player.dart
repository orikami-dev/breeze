/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Ensemble »: what the session needs of the player, so that
/// the sync can be tested with a simulated player. [MusifyEnsemblePlayer]
/// is Musify's audio handler; nothing in it is changed.
library;

import 'dart:async';

import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/services/settings_manager.dart' show shuffleNotifier;

abstract class EnsemblePlayer {
  /// Musify's song map of what plays, or null.
  Map? get currentSong;

  /// The songs after it in the queue.
  List<Map> get upcoming;

  bool get playing;

  /// Loaded and able to play (not loading or buffering).
  bool get ready;

  Duration get position;
  double get speed;

  /// Something changed: song, play/pause, a seek, the queue.
  Stream<void> get changes;

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// The speed, without saving it as the listener's choice.
  Future<void> setSpeed(double speed);
  Future<void> next();
  Future<void> previous();

  /// Replaces the queue with [songs] and plays the first one (guests).
  Future<void> playQueue(List<Map> songs);

  /// Adds [song] so that it plays after the songs in [after] that are
  /// still to come, or right after the current song (party adds).
  Future<void> insertAfter(Map song, Set<String> after);

  /// Takes the next copy of [songId] out of the songs to come.
  Future<void> removeUpcoming(String songId);

  /// Keeps the queue to put it back when the session ends (guests).
  EnsembleQueueSnapshot? snapshot();
  Future<void> restore(EnsembleQueueSnapshot snapshot);
}

class EnsembleQueueSnapshot {
  const EnsembleQueueSnapshot({
    required this.queue,
    required this.original,
    required this.index,
    required this.shuffle,
    required this.position,
    required this.speed,
  });

  final List<Map> queue;
  final List<Map> original;
  final int index;
  final bool shuffle;
  final Duration position;
  final double speed;
}

/// Where a party song goes: after the last of [after] still to come, or
/// right after the current song.
int ensembleInsertIndex(
  List<String?> queueIds,
  int currentIndex,
  Set<String> after,
) {
  var target = currentIndex + 1;
  for (var i = currentIndex + 1; i < queueIds.length; i++) {
    if (after.contains(queueIds[i])) target = i + 1;
  }
  return target.clamp(0, queueIds.length);
}

class MusifyEnsemblePlayer implements EnsemblePlayer {
  AudioPlayer get _player => audioHandler.audioPlayer;

  @override
  Map? get currentSong => audioHandler.currentSong;

  @override
  List<Map> get upcoming {
    final queue = audioHandler.browserQueue;
    final index = audioHandler.currentQueueIndex;
    if (index < 0 || index >= queue.length) return const [];
    return queue.sublist(index + 1);
  }

  @override
  bool get playing => _player.playing;

  @override
  bool get ready => _player.processingState == ProcessingState.ready;

  @override
  Duration get position => _player.position;

  @override
  double get speed => _player.speed;

  @override
  Stream<void> get changes => audioHandler.playbackState
      .map(
        (s) => (s.playing, s.processingState, s.updatePosition, s.queueIndex),
      )
      .distinct()
      .map((_) {});

  @override
  Future<void> play() => audioHandler.play();

  @override
  Future<void> pause() => audioHandler.pause();

  @override
  Future<void> seek(Duration position) => audioHandler.seek(position);

  @override
  Future<void> setSpeed(double speed) async {
    try {
      await _player.setSpeed(speed);
    } catch (e) {
      logger.log('Ensemble: speed not set: $e');
    }
  }

  @override
  Future<void> next() => audioHandler.skipToNext();

  @override
  Future<void> previous() => audioHandler.skipToPrevious();

  @override
  Future<void> playQueue(List<Map> songs) => audioHandler.addPlaylistToQueue(
    songs,
    replace: true,
    startIndex: 0,
    shuffle: false,
  );

  @override
  Future<void> insertAfter(Map song, Set<String> after) async {
    await audioHandler.addToQueue(song);
    final queue = audioHandler.browserQueue;
    final last = queue.length - 1;
    if (last < 0) return;
    final ids = [for (final s in queue.take(last)) s['ytid']?.toString()];
    final target = ensembleInsertIndex(
      ids,
      audioHandler.currentQueueIndex,
      after,
    );
    if (target < last) await audioHandler.reorderQueue(last, target);
  }

  @override
  Future<void> removeUpcoming(String songId) async {
    final queue = audioHandler.browserQueue;
    for (var i = audioHandler.currentQueueIndex + 1; i < queue.length; i++) {
      if (queue[i]['ytid'] == songId) {
        await audioHandler.removeFromQueue(i);
        return;
      }
    }
  }

  @override
  EnsembleQueueSnapshot? snapshot() {
    final queue = audioHandler.browserQueue;
    if (queue.isEmpty) return null;
    return EnsembleQueueSnapshot(
      queue: [for (final s in queue) Map.of(s)],
      original: [for (final s in audioHandler.ondeaOriginalQueue) Map.of(s)],
      index: audioHandler.currentQueueIndex,
      shuffle: shuffleNotifier.value,
      position: _player.position,
      speed: _player.speed,
    );
  }

  @override
  Future<void> restore(EnsembleQueueSnapshot snapshot) async {
    try {
      await audioHandler.pause();
      await _player.setSpeed(snapshot.speed);
      if (shuffleNotifier.value != snapshot.shuffle) {
        shuffleNotifier.value = snapshot.shuffle;
        unawaited(Hive.box('settings').put('shuffleEnabled', snapshot.shuffle));
        await _player.setShuffleModeEnabled(snapshot.shuffle);
      }
      audioHandler.ondeaRestoreQueue(
        snapshot.queue,
        snapshot.original,
        snapshot.index.clamp(0, snapshot.queue.length - 1),
      );
      await audioHandler.ondeaLoadPaused(snapshot.position);
    } catch (e) {
      logger.log('Ensemble: queue not put back: $e');
    }
  }
}
