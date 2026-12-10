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
import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/reprise/resume_session.dart';
import 'package:musify/ongaku/reprise/resume_store.dart';

/// What the resume needs from the player (Musify's audio handler in the
/// app, a fake in tests).
abstract interface class ResumeHost {
  /// The queue as it plays, the order before shuffle (empty without
  /// shuffle) and the current index.
  List<Map> get queue;
  List<Map> get originalQueue;
  int get queueIndex;

  /// The current song; its id is the queue entry id.
  MediaItem? get currentItem;
  Stream<MediaItem?> get itemChanges;
  Stream<List<Map>> get queueChanges;
  Stream<bool> get playingChanges;
  Stream<Duration> get positionChanges;
  Duration get position;
  bool get playing;

  /// Whether the player holds the current song (loaded or loading).
  bool get holdsCurrentSong;

  /// Puts [songs] in the queue with [index] current, without playing.
  void restoreQueue(
    List<Map<String, dynamic>> songs,
    List<Map<String, dynamic>> original,
    int index,
  );

  /// Loads the current song paused at [position], quietly: no error
  /// banner, no play counted. False when it could not be loaded.
  Future<bool> loadPaused(Duration position);

  /// Plays queue [index] the usual way (from its start).
  Future<void> playFromQueue(int index);
}

/// « Reprendre la lecture »: keeps the queue, the current song and its
/// position, and puts them back, paused, at the next start.
///
/// Writes are cheap: the queue (up to [resumeMaxSongs] songs) only when it
/// changes, the small spot record when the song changes, on pause, every
/// [saveEvery] of playback and when the app leaves the screen.
class ResumeController {
  ResumeController(
    this._host,
    this._store, {
    this._enabled,
    this.saveEvery = const Duration(seconds: 10),
    this.debounce = const Duration(seconds: 1),
    this.readTimeout = const Duration(seconds: 5),
    void Function(String message, [Object? error])? log,
  }) : _log = log ?? ((_, [_]) {});

  final ResumeHost _host;
  final ResumeStore _store;
  final ValueListenable<bool>? _enabled;
  final void Function(String message, [Object? error]) _log;

  /// Time of playback between two writes of the position.
  final Duration saveEvery;

  /// Wait before writing after a change (many changes come together).
  final Duration debounce;

  /// Longest wait for the stored session before a play goes on without it.
  final Duration readTimeout;

  bool get enabled => _enabled?.value ?? true;

  final _subscriptions = <StreamSubscription<Object?>>[];
  Future<void>? _ready;
  Future<void> _writes = Future.value();

  // The session put back and not loaded yet.
  ResumeSession? _pending;
  String? _pendingKey;
  Future<bool>? _loading;
  bool _prepared = false;

  // What was written last.
  ResumeSnapshot? _snapshot;
  String? _queueSignature;
  Map<String, dynamic>? _lastSpot;
  Timer? _queueTimer;
  Timer? _spotTimer;
  bool _live = false;
  bool _disposed = false;

  // Breeze 2.5: the song playing was started during « Mode invité ». After
  // the guest leaves, the music goes on but the resume point put back at
  // exit stays until the next song.
  bool _guestHold = false;

  /// Done once the stored session was read (and put back, if any).
  Future<void> get ready => _ready ?? Future.value();

  /// Whether the session put back is still the current song, not loaded.
  bool get hasPendingSession =>
      _pending != null &&
      _pendingKey != null &&
      _host.currentItem?.id == _pendingKey;

  /// Reads the stored session, puts it back, then follows the player.
  /// [loadNow]: also load the song (paused) at once, so the player shows
  /// its position; otherwise it loads on [prepare] or on play.
  Future<void> start({bool loadNow = false}) {
    _enabled?.addListener(_onEnabledChanged);
    return _ready ??= _restore(loadNow: loadNow).whenComplete(_follow);
  }

  void dispose() {
    _disposed = true;
    _enabled?.removeListener(_onEnabledChanged);
    _queueTimer?.cancel();
    _spotTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  // ------------------------------------------------------------ restore

  Future<void> _restore({required bool loadNow}) async {
    try {
      if (!enabled) {
        await _store.clear();
        return;
      }
      final (queueRecord, spotRecord) = await _store.read();
      final session = ResumeSession.fromRecords(queueRecord, spotRecord);
      if (session == null) return;
      // Something already plays (the car, the tile, a link): keep it.
      if (_host.queue.isNotEmpty || _host.currentItem != null) return;
      _host.restoreQueue(session.songs, session.original, session.index);
      final index = _host.queueIndex;
      if (index < 0 || index >= _host.queue.length) return;
      _pending = session;
      _pendingKey = _host.currentItem?.id;
      // What is stored is what the player now holds: nothing to rewrite
      // (a window cut from a longer queue is written again, from 0).
      final snapshot = ResumeSnapshot.capture(
        _host.queue,
        _host.originalQueue,
        index,
      );
      if (snapshot != null && (queueRecord! as Map)['offset'] == 0) {
        _snapshot = snapshot;
        _queueSignature = _signature(snapshot);
        _lastSpot = ResumeSnapshot.spot(
          _host.queue[index],
          index,
          session.position,
        );
      }
      _log('Resume: last session put back (${session.songs.length} songs)');
      if (loadNow) unawaited(prepare());
    } catch (error) {
      _log('Resume: the last session could not be read', error);
    }
  }

  /// Loads the session's song paused where it stopped, so the player
  /// shows the right position. Nothing when there is no such session.
  Future<bool> prepare() async {
    if (!hasPendingSession || _prepared) return false;
    return _load();
  }

  Future<bool> _load() {
    final session = _pending;
    if (session == null) return Future.value(false);
    return _loading ??= () async {
      try {
        final loaded = await _host.loadPaused(session.position);
        if (loaded && identical(session, _pending)) _prepared = true;
        return loaded;
      } catch (error) {
        _log('Resume: loading the last song failed', error);
        return false;
      } finally {
        _loading = null;
      }
    }();
  }

  /// Called before the player plays: when the session put back is still
  /// the current song and not loaded, loads it where it stopped. True when
  /// the play was handled here (the song could not be loaded quietly, so
  /// it was played the usual way).
  Future<bool> beforePlay() async {
    try {
      await ready.timeout(readTimeout);
    } catch (_) {
      // The store is slow or broken: play without it.
    }
    if (!hasPendingSession) {
      _clearPending();
      return false;
    }
    // A load already running (the app just opened) is waited for, so the
    // song does not start at 0 and then jump.
    final running = _loading;
    if (running != null) await running;
    if ((_prepared && _host.holdsCurrentSong) || await _load()) {
      _clearPending();
      return false;
    }
    if (!hasPendingSession) return false;
    _clearPending();
    // Offline, file gone, stream refused: Musify's usual path (from the
    // start, with its own retries and messages), as when the user taps it.
    await _host.playFromQueue(_host.queueIndex);
    return true;
  }

  void _clearPending() {
    _pending = null;
    _prepared = false;
  }

  /// Whether [song] is the session put back and still waiting (a play of
  /// it should continue it rather than start it over).
  bool isPendingSong(Map song) =>
      hasPendingSession &&
      song['ytid']?.toString() == _host.currentItem?.extras?['ytid'];

  // ------------------------------------------------------------- saving

  void _follow() {
    if (_disposed) return;
    _subscriptions
      ..add(
        _host.queueChanges.listen((_) {
          if (OndeaGuestMode.isGuest) _guestHold = true; // Breeze 2.5
          _scheduleQueue();
        }),
      )
      ..add(_host.itemChanges.listen(_onItem))
      ..add(
        _host.playingChanges.listen((playing) {
          if (!playing) unawaited(_saveSpot());
        }),
      )
      ..add(_host.positionChanges.listen(_onPosition));
  }

  void _onEnabledChanged() {
    if (enabled) {
      unawaited(flush());
    } else {
      _queueTimer?.cancel();
      _spotTimer?.cancel();
      _forget();
    }
  }

  void _onItem(MediaItem? item) {
    // Breeze 2.5: a song begun by a guest is held; the first one after the
    // guest left saves the queue as it is now (it changed unseen).
    if (OndeaGuestMode.isGuest) {
      _guestHold = true;
    } else if (_guestHold) {
      _guestHold = false;
      _scheduleQueue();
    }
    if (item?.extras?['isLive'] == true) {
      // A radio is not kept: nothing comes back after it.
      if (!_live) {
        _live = true;
        _queueTimer?.cancel();
        _spotTimer?.cancel();
        _forget();
      }
      return;
    }
    if (_live && item != null) {
      _live = false;
      _scheduleQueue();
    }
    _scheduleSpot();
  }

  void _onPosition(Duration position) {
    if (!_host.playing || !_host.holdsCurrentSong) return;
    final saved = _lastSpot;
    final savedMs = saved?['ms'];
    if (saved == null ||
        savedMs is! int ||
        (position.inMilliseconds - savedMs).abs() >= saveEvery.inMilliseconds) {
      unawaited(_saveSpot());
    }
  }

  void _scheduleQueue() {
    if (_disposed) return;
    _queueTimer?.cancel();
    _queueTimer = Timer(debounce, () => unawaited(_saveQueue()));
  }

  void _scheduleSpot() {
    if (_disposed) return;
    _spotTimer?.cancel();
    _spotTimer = Timer(debounce, () => unawaited(_saveSpot()));
  }

  /// Writes what is waiting now (the app leaves the screen).
  Future<void> flush() async {
    _queueTimer?.cancel();
    _spotTimer?.cancel();
    await _saveQueue();
    await _writes;
  }

  // Breeze 2.5: a guest's queue never becomes the resume point.
  bool get _canSave =>
      !_disposed &&
      enabled &&
      !_live &&
      _ready != null &&
      !OndeaGuestMode.isGuest &&
      !_guestHold;

  Future<void> _saveQueue() async {
    if (!_canSave) return;
    final queue = _host.queue;
    final snapshot = ResumeSnapshot.capture(
      queue,
      _host.originalQueue,
      _host.queueIndex,
    );
    if (snapshot == null) {
      if (queue.isEmpty) _forget();
      return;
    }
    final signature = _signature(snapshot);
    if (signature != _queueSignature) {
      _queueSignature = signature;
      _snapshot = snapshot;
      _write(() => _store.writeQueue(snapshot.queueRecord));
      // The spot follows its queue (the index may have moved).
      _lastSpot = null;
    }
    await _saveSpot();
  }

  Future<void> _saveSpot() async {
    if (!_canSave) return;
    final index = _host.queueIndex;
    final queue = _host.queue;
    if (index < 0 || index >= queue.length) return;
    final snapshot = _snapshot;
    if (snapshot == null || !snapshot.covers(index)) {
      // The queue record does not hold this song yet.
      return _saveQueue();
    }
    final song = queue[index];
    final spot = ResumeSnapshot.spot(song, index, _positionOf(song));
    if (spot == null || _sameSpot(spot, _lastSpot)) return;
    _lastSpot = spot;
    _write(() => _store.writeSpot(spot));
    await _writes;
  }

  /// The position to keep for [song]: the player's when it holds the
  /// song, otherwise the one kept before (a session put back and not
  /// loaded keeps its position).
  Duration _positionOf(Map song) {
    final entry = song['queueEntryId']?.toString();
    if (hasPendingSession && !_prepared) return _pending!.position;
    if (_host.holdsCurrentSong && _host.currentItem?.id == entry) {
      return _host.position;
    }
    final last = _lastSpot;
    if (last != null && last['entry'] == entry && last['ms'] is int) {
      return Duration(milliseconds: last['ms'] as int);
    }
    return Duration.zero;
  }

  static bool _sameSpot(Map<String, dynamic> a, Map<String, dynamic>? b) {
    if (b == null) return false;
    final aMs = a['ms'] as int;
    final bMs = b['ms'];
    return a['entry'] == b['entry'] &&
        a['ytid'] == b['ytid'] &&
        a['index'] == b['index'] &&
        bMs is int &&
        (aMs - bMs).abs() < 1000;
  }

  static String _signature(ResumeSnapshot snapshot) {
    final record = snapshot.queueRecord;
    final songs = record['songs'] as List;
    final original = record['original'] as List;
    final buffer = StringBuffer('${snapshot.offset}|${original.length}|');
    for (final song in songs) {
      buffer
        ..write((song as Map)['queueEntryId'] ?? song['ytid'])
        ..write(',');
    }
    return buffer.toString();
  }

  void _forget() {
    _snapshot = null;
    _queueSignature = null;
    _lastSpot = null;
    _write(_store.clear);
  }

  void _write(Future<void> Function() write) {
    _writes = _writes.then((_) => write()).catchError((Object error) {
      _log('Resume: the session could not be saved', error);
    });
  }
}
