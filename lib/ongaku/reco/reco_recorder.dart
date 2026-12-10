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
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/ongaku/filtres/filtres_binding.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/scrobble/scrobble_binding.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart'
    show isSongAlreadyOffline, userLikedSongsList;
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;
import 'package:musify/services/settings_manager.dart' show wrappedEnabled;
import 'package:musify/utilities/mediaitem.dart';

/// Called once by Musify's audio handler when it is built (`// Ondéa:` in
/// its constructor): opens the signals' box and follows the player.
void ondeaWatchListening(MusifyAudioHandler handler) {
  unawaited(OndeaReco.open());
  OndeaListeningRecorder.attach(handler);
  ondeaWatchScrobbling(handler); // Breeze 2.1: ListenBrainz, Last.fm
  ondeaWatchFiltres(handler); // Breeze 2.3: « Ne plus proposer », radio
}

/// Most like / unlike or playlist changes taken from one update: more is
/// an import, a restore or a sync, not a choice about one song.
const _maxChangesAtOnce = 3;

/// Follows the audio handler (the current song, the player's state) and
/// Musify's favourites and playlists, and turns them into taste signals.
/// Only observes: playback, statistics and the library work as before.
class OndeaListeningRecorder {
  OndeaListeningRecorder._(this._handler, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _tracker = PlaySessionTracker(clock: clock);

  static OndeaListeningRecorder? _current;

  /// Follows [handler] (a new handler replaces the previous one).
  static void attach(MusifyAudioHandler handler) {
    _current?.dispose();
    _current = OndeaListeningRecorder._(handler).._start();
  }

  final MusifyAudioHandler _handler;
  final DateTime Function() _clock;
  final PlaySessionTracker _tracker;
  StreamSubscription<MediaItem?>? _itemSubscription;
  StreamSubscription<PlayerState>? _stateSubscription;
  Set<String> _liked = {};
  Map<String, Set<String>> _playlists = {};

  void _start() {
    _itemSubscription = _handler.mediaItem.listen(
      _onItem,
      onError: (Object _) {},
    );
    _stateSubscription = _handler.audioPlayer.playerStateStream.listen(
      _onState,
      onError: (Object _) {},
    );
    try {
      _liked = _likedIds(userLikedSongsList.value);
      _rememberLiked(userLikedSongsList.value);
      userLikedSongsList.addListener(_onLiked);
      _playlists = _playlistSongs(userCustomPlaylists.value);
      userCustomPlaylists.addListener(_onPlaylists);
    } catch (_) {
      // Library not loaded (tests): no like or playlist signal.
    }
    recoPersonalize.addListener(_onSwitch);
    // Breeze 2.5: a song begun by a guest is not the owner's afterwards.
    OndeaGuestMode.active.addListener(_onSwitch);
    try {
      wrappedEnabled.addListener(_onSwitch);
    } catch (_) {}
  }

  void dispose() {
    _itemSubscription?.cancel();
    _stateSubscription?.cancel();
    try {
      userLikedSongsList.removeListener(_onLiked);
      userCustomPlaylists.removeListener(_onPlaylists);
    } catch (_) {}
    recoPersonalize.removeListener(_onSwitch);
    OndeaGuestMode.active.removeListener(_onSwitch);
    try {
      wrappedEnabled.removeListener(_onSwitch);
    } catch (_) {}
  }

  void _onSwitch() {
    if (!OndeaReco.recording) _tracker.reset();
  }

  // ------------------------------------------------------------- plays

  void _save(PlayRecord? record) {
    if (record == null || !OndeaReco.recording) return;
    final id = record.song['ytid']?.toString() ?? '';
    if (!isSignalId(id)) return;
    var downloaded = false;
    try {
      downloaded = !id.startsWith('local_') && isSongAlreadyOffline(id);
    } catch (_) {}
    OndeaReco.record(record.toEvent(downloaded: downloaded));
  }

  Duration _position() {
    try {
      return _handler.audioPlayer.position;
    } catch (_) {
      return Duration.zero;
    }
  }

  void _onItem(MediaItem? item) {
    if (!OndeaReco.recording) {
      _tracker.reset();
      return;
    }
    _tracker.onPosition(_position());
    if (item == null) {
      _save(_tracker.onStopped());
      return;
    }
    final song = mediaItemToMap(item);
    final id = song['ytid']?.toString() ?? '';
    // Radios are live streams, not songs: they say nothing about taste.
    if (id.isEmpty || song['isLive'] == true) {
      _save(_tracker.onStopped());
      return;
    }
    _save(_tracker.onSong(song, key: item.id, duration: item.duration));
  }

  void _onState(PlayerState state) {
    if (!OndeaReco.recording) {
      _tracker.reset();
      return;
    }
    _tracker.onPosition(_position());
    switch (state.processingState) {
      case ProcessingState.completed:
        _save(_tracker.onCompleted());
        return;
      case ProcessingState.idle when !state.playing:
        _save(_tracker.onStopped());
        return;
      default:
        break;
    }
    final playing =
        state.playing && state.processingState == ProcessingState.ready;
    if (playing && _tracker.currentId == null) {
      // Followed again after a stop or an error, on the same song.
      final item = _handler.mediaItem.valueOrNull;
      if (item != null && item.extras?['isLive'] != true) {
        _tracker.onSong(
          mediaItemToMap(item),
          key: item.id,
          duration: item.duration,
        );
      }
    }
    var speed = 1.0;
    try {
      speed = _handler.audioPlayer.speed;
    } catch (_) {}
    _tracker.onPlaying(playing, speed: speed);
  }

  // ------------------------------------------------- likes and playlists

  static Set<String> _likedIds(List songs) => {
    for (final song in songs)
      if (song is Map && (song['ytid']?.toString() ?? '').isNotEmpty)
        song['ytid'].toString(),
  };

  void _onLiked() {
    final songs = userLikedSongsList.value;
    final ids = _likedIds(songs);
    final added = ids.difference(_liked);
    final removed = _liked.difference(ids);
    _liked = ids;
    if (added.length + removed.length <= _maxChangesAtOnce) {
      final now = _clock();
      for (final song in songs) {
        if (song is Map && added.contains(song['ytid']?.toString())) {
          OndeaReco.record(TasteEvent.about(TasteKind.like, song, at: now));
        }
      }
      for (final id in removed) {
        final song = _lastLikedCopy[id] ?? {'ytid': id};
        OndeaReco.record(TasteEvent.about(TasteKind.unlike, song, at: now));
      }
    }
    _rememberLiked(songs);
  }

  /// A copy of the favourites, to know the title and artist of a song
  /// once it has left them.
  Map<String, Map> _lastLikedCopy = {};

  void _rememberLiked(List songs) {
    _lastLikedCopy = {
      for (final song in songs.take(500))
        if (song is Map)
          '${song['ytid']}': {
            'ytid': song['ytid'],
            'title': song['title'],
            'artist': song['artist'],
          },
    };
  }

  static Map<String, Set<String>> _playlistSongs(List playlists) => {
    for (final playlist in playlists)
      if (playlist is Map && playlist['ytid'] != null)
        playlist['ytid'].toString(): {
          for (final song
              in playlist['list'] is List ? playlist['list'] as List : const [])
            if (song is Map && song['ytid'] != null) song['ytid'].toString(),
        },
  };

  void _onPlaylists() {
    final playlists = userCustomPlaylists.value;
    final next = _playlistSongs(playlists);
    final added = <Map>[];
    for (final playlist in playlists) {
      final id = playlist['ytid']?.toString();
      final list = playlist['list'];
      if (id == null || list is! List) continue;
      final before = _playlists[id] ?? const <String>{};
      for (final song in list) {
        if (song is Map && !before.contains(song['ytid']?.toString())) {
          added.add(song);
        }
      }
    }
    _playlists = next;
    if (added.isEmpty || added.length > _maxChangesAtOnce) return;
    final now = _clock();
    for (final song in added) {
      OndeaReco.record(TasteEvent.about(TasteKind.playlistAdd, song, at: now));
    }
  }

  @visibleForTesting
  static OndeaListeningRecorder? get current => _current;
}
