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

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:just_audio/just_audio.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';
import 'package:musify/services/audio_service.dart' show MusifyAudioHandler;
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// The podcast source: an episode's song id names its key; the library
/// knows its audio address (from the feed, kept in Hive).
class PodcastSource extends OndeaSource {
  const PodcastSource();

  @override
  String get id => podcastSourceId;

  @override
  Future<String?> streamUrl(String itemId) async {
    if (!isPodcastKey(itemId)) return null;
    return PodcastLibrary.instance.audioUrlOf(itemId);
  }
}

/// The source to register (`sources_init.dart`); starts loading the
/// library.
OndeaSource ondeaPodcastSource() {
  unawaited(PodcastLibrary.instance.open());
  return const PodcastSource();
}

/// Plays [episode] alone, from where it was left.
Future<void> playPodcastEpisode(PodcastEpisode episode, [PodcastShow? show]) =>
    audioHandler.addPlaylistToQueue([
      PodcastLibrary.instance.songOf(episode, show),
    ], replace: true);

/// "Lire à la suite": after the current song.
Future<void> queuePodcastEpisode(PodcastEpisode episode, [PodcastShow? show]) =>
    audioHandler.addToQueue(
      PodcastLibrary.instance.songOf(episode, show),
      playNext: true,
    );

/// Moves the current episode [by] (−15 s, +30 s), within its length.
Future<void> podcastSkip(Duration by) async {
  final player = audioHandler.audioPlayer;
  final total = player.duration;
  var target = player.position + by;
  if (target < Duration.zero) target = Duration.zero;
  if (total != null && target > total) target = total;
  await audioHandler.seek(target);
}

bool _started = false;

/// At start: where episodes are left is followed, and the subscriptions
/// are read again every few hours while the app runs (no background work).
void ondeaStartPodcasts(MusifyAudioHandler handler) {
  if (_started) return;
  _started = true;
  final library = PodcastLibrary.instance;
  PodcastPositionKeeper(
    library: library,
    items: handler.mediaItem,
    states: handler.audioPlayer.playerStateStream,
    position: () => handler.audioPlayer.position,
    duration: () => handler.audioPlayer.duration,
    seek: handler.seek,
  ).start();
  Future<void> refresh() async {
    await library.open();
    if (!library.hasSubscriptions || offlineMode.value) return;
    await library.refreshSubscriptions();
  }

  Timer(const Duration(seconds: 20), () => unawaited(refresh()));
  Timer.periodic(PodcastLibrary.refreshEvery, (_) => unawaited(refresh()));
}

/// Keeps the place reached in each episode, apart from the music:
/// * an episode that starts again goes back to where it was left;
/// * while it plays, its place is saved every few seconds and on pause;
/// * near its end (or at its end) it counts as heard.
///
/// Only observes the player; songs are left alone.
class PodcastPositionKeeper {
  PodcastPositionKeeper({
    required this.library,
    required this.items,
    required this.states,
    required this.position,
    required this.duration,
    required this.seek,
    this.every = const Duration(seconds: 5),
  });

  final PodcastLibrary library;
  final Stream<MediaItem?> items;
  final Stream<PlayerState> states;
  final Duration Function() position;
  final Duration? Function() duration;
  final Future<void> Function(Duration) seek;
  final Duration every;

  StreamSubscription<MediaItem?>? _itemSub;
  StreamSubscription<PlayerState>? _stateSub;
  Timer? _timer;

  /// The episode playing (its key), or null for a song.
  String? _key;

  /// Where to go once the episode's audio is ready.
  Duration? _resumeAt;

  /// The new audio has started loading since the episode changed (the
  /// "ready" before that belongs to the previous song).
  bool _loading = false;

  /// The episode's own audio is ready (and back at its place): from now on
  /// the player's position is the episode's.
  bool _placed = false;

  void start() {
    _itemSub = items.listen(_onItem, onError: (Object _) {});
    _stateSub = states.listen(_onState, onError: (Object _) {});
    _timer = Timer.periodic(every, (_) => _save());
  }

  void dispose() {
    _itemSub?.cancel();
    _stateSub?.cancel();
    _timer?.cancel();
  }

  @visibleForTesting
  String? get currentKey => _key;

  void _onItem(MediaItem? item) {
    final key = podcastKeyOf(item?.extras?['ytid'] ?? item?.id);
    if (key == _key) return;
    // The previous episode keeps its place saved a few seconds ago (the
    // player may already be on the new audio).
    _key = key;
    _loading = false;
    _placed = false;
    _resumeAt = null;
    if (key == null) return;
    final progress = library.progressOf(key);
    if (progress.started) _resumeAt = progress.position;
  }

  void _onState(PlayerState state) {
    final key = _key;
    if (key == null) return;
    switch (state.processingState) {
      case ProcessingState.loading:
      case ProcessingState.buffering:
      case ProcessingState.idle:
        _loading = true;
      case ProcessingState.ready:
        if (_loading && !_placed) {
          _placed = true;
          final at = _resumeAt;
          _resumeAt = null;
          if (at != null && position() < at) {
            unawaited(
              seek(at).catchError((Object e) {
                logger.log('Podcast: could not resume', error: e);
              }),
            );
          } else if (library.progressOf(key).played) {
            // Heard again from the start: no longer "heard".
            library.markPlayed(key, false);
          }
          return;
        }
        if (!state.playing) _save();
      case ProcessingState.completed:
        if (_placed) library.markPlayed(key, true);
        // Nothing more to save until the episode is loaded again.
        _placed = false;
    }
  }

  void _save() {
    final key = _key;
    if (key == null || !_placed) return;
    Duration now;
    try {
      now = position();
    } catch (_) {
      return;
    }
    if (now <= Duration.zero) return;
    library.savePosition(key, now, duration());
  }
}
