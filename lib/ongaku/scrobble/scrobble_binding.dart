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
import 'package:just_audio/just_audio.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/scrobble/scrobble_rule.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/utilities/mediaitem.dart';

/// Breeze 2.1: called with the taste recorder by `ondeaWatchListening`
/// (`lib/ongaku/reco/reco_recorder.dart`), which Musify's audio handler
/// calls once: follows the same events (current song, player state) to
/// scrobble. No hook of its own in the audio handler.
void ondeaWatchScrobbling(MusifyAudioHandler handler) {
  try {
    OndeaScrobbler.instance.start();
    OndeaScrobbleBinding.attach(
      items: handler.mediaItem,
      states: handler.audioPlayer.playerStateStream,
      currentItem: () => handler.mediaItem.valueOrNull,
      speed: () => handler.audioPlayer.speed,
    );
  } catch (_) {
    // Scrobbling never stops the player from starting.
  }
}

/// Turns the player's events into [ScrobbleTracker] calls and the
/// tracker's results into [OndeaScrobbler] calls. Only observes.
class OndeaScrobbleBinding {
  OndeaScrobbleBinding({
    required Stream<MediaItem?> items,
    required Stream<PlayerState> states,
    required this.currentItem,
    required this.speed,
    OndeaScrobbler? scrobbler,
    DateTime Function()? clock,
  }) : _scrobblerOverride = scrobbler {
    _tracker = ScrobbleTracker(
      clock: clock,
      onNowPlaying: (track) => _scrobbler.nowPlaying(track),
      onScrobble: (track) => unawaited(_scrobbler.scrobble(track)),
    );
    _items = items.listen(_onItem, onError: (Object _) {});
    _states = states.listen(_onState, onError: (Object _) {});
  }

  static OndeaScrobbleBinding? _current;

  /// Follows the player (a new binding replaces the previous one).
  static void attach({
    required Stream<MediaItem?> items,
    required Stream<PlayerState> states,
    required MediaItem? Function() currentItem,
    required double Function() speed,
  }) {
    _current?.dispose();
    _current = OndeaScrobbleBinding(
      items: items,
      states: states,
      currentItem: currentItem,
      speed: speed,
    );
  }

  /// The player's current song and speed, read when needed.
  final MediaItem? Function() currentItem;
  final double Function() speed;
  final OndeaScrobbler? _scrobblerOverride;
  late final ScrobbleTracker _tracker;
  late final StreamSubscription<MediaItem?> _items;
  late final StreamSubscription<PlayerState> _states;
  Timer? _due;

  OndeaScrobbler get _scrobbler =>
      _scrobblerOverride ?? OndeaScrobbler.instance;

  @visibleForTesting
  ScrobbleTracker get tracker => _tracker;

  void dispose() {
    _due?.cancel();
    unawaited(_items.cancel());
    unawaited(_states.cancel());
  }

  bool get _active {
    // Breeze 2.5: nothing a guest plays is sent (« Mode invité »).
    if (OndeaGuestMode.isGuest) return false;
    try {
      return _scrobbler.active;
    } catch (_) {
      return false;
    }
  }

  void _follow(MediaItem item) {
    final song = mediaItemToMap(item);
    if ((song['ytid']?.toString() ?? '').isEmpty) {
      _tracker.onStopped();
      return;
    }
    _tracker.onSong(song, key: item.id, duration: item.duration);
  }

  void _onItem(MediaItem? item) {
    if (!_active) return _off();
    if (item == null) {
      _tracker.onStopped();
    } else {
      _follow(item);
    }
    _arm(_tracker.check());
  }

  void _onState(PlayerState state) {
    if (!_active) return _off();
    switch (state.processingState) {
      case ProcessingState.completed:
        _tracker.onCompleted();
        return _arm(null);
      case ProcessingState.idle when !state.playing:
        _tracker.onStopped();
        return _arm(null);
      default:
        break;
    }
    final playing =
        state.playing && state.processingState == ProcessingState.ready;
    if (playing && _tracker.currentKey == null) {
      // Followed again after a stop, an error or a resume of scrobbling.
      final item = currentItem();
      if (item != null) _follow(item);
    }
    var rate = 1.0;
    try {
      rate = speed();
    } catch (_) {}
    _tracker.onPlaying(playing, speed: rate);
    _arm(_tracker.check());
  }

  void _off() {
    _tracker.reset();
    _arm(null);
  }

  /// Checks again when the current play should be due.
  void _arm(Duration? due) {
    _due?.cancel();
    _due = null;
    if (due == null) return;
    _due = Timer(due + const Duration(milliseconds: 250), () {
      _due = null;
      if (!_active) return _off();
      _arm(_tracker.check());
    });
  }
}
