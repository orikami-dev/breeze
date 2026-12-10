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

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/storage/download_flow.dart';

/// Where the download queue is kept between launches.
abstract class DownloadQueueStore {
  List<Map<String, dynamic>> readSongs();
  Future<void> writeSongs(List<Map<String, dynamic>> songs);
  List<Map<String, dynamic>> readPlaylists();
  Future<void> writePlaylists(List<Map<String, dynamic>> playlists);
}

/// Store for tests.
class MemoryDownloadQueueStore implements DownloadQueueStore {
  List<Map<String, dynamic>> songs = [];
  List<Map<String, dynamic>> playlists = [];

  @override
  List<Map<String, dynamic>> readSongs() => songs;

  @override
  Future<void> writeSongs(List<Map<String, dynamic>> value) async =>
      songs = [for (final s in value) Map.of(s)];

  @override
  List<Map<String, dynamic>> readPlaylists() => playlists;

  @override
  Future<void> writePlaylists(List<Map<String, dynamic>> value) async =>
      playlists = [for (final p in value) Map.of(p)];
}

/// Song fields worth keeping to download a song again after a restart.
const _songFields = {
  'id',
  'ytid',
  'title',
  'artist',
  'album',
  'artistId',
  'videoAuthor',
  'image',
  'lowResImage',
  'highResImage',
  'duration',
  'isLive',
};

/// A song map reduced to plain values that the store can keep.
Map<String, dynamic> queueableSong(Map song) => {
  for (final MapEntry(:key, :value) in song.entries)
    if (_songFields.contains(key) &&
        (value == null || value is String || value is num || value is bool))
      key.toString(): value,
};

String? _songId(Object? song) {
  if (song is! Map) return null;
  final id = song['ytid']?.toString();
  return id == null || id.isEmpty ? null : id;
}

/// Downloads that survive the app being closed or killed.
///
/// Every download goes through [track]: the song is written to the store
/// before it starts and removed once it is done, so a download cut short
/// (app killed, phone restarted) is still in the store at the next launch
/// and [resume] starts it again. A song is never downloaded twice at once:
/// a second request joins the first. Playlists being downloaded are kept
/// too, so the songs not reached yet are downloaded after a restart.
class DownloadTracker {
  DownloadTracker(this.store, {this.maxAttempts = 3, this.slots});

  final DownloadQueueStore store;

  /// Breeze 2.3: a few downloads at once for the whole app; the other
  /// songs wait in the queue (and in the store) for their turn.
  final DownloadSlots? slots;

  /// Breeze 2.3: songs downloaded whose entry in the list of downloads is
  /// not on disk yet (it is written a few seconds later, see
  /// [CoalescedSave]): they stay in the store until [releaseDone], so a
  /// song is downloaded again after a crash rather than lost.
  bool holdDone = false;
  final Set<String> _done = {};

  /// A song that failed this many times leaves the queue (deleted video,
  /// no stream): it is not retried at every launch forever.
  final int maxAttempts;

  final Map<String, Future<bool>> _running = {};

  /// Songs waiting or downloading, for the Stockage page.
  final pending = ValueNotifier<int>(0);

  /// Breeze 2.3: [pending] for pages, at most once per second during a
  /// batch (the Stockage page rebuilds whole).
  late final pendingView = CoalescedValueListenable<int>(
    pending,
    interval: const Duration(seconds: 1),
  );

  bool _resuming = false;

  bool isRunning(String id) => _running.containsKey(id);

  /// Reads the count of waiting songs from the store.
  void refresh() => pending.value = _count(store.readSongs());

  int _count(List<Map<String, dynamic>> songs) =>
      songs.where((s) => !_done.contains(s['ytid'])).length;

  /// The list of downloads is on disk: the songs held by [holdDone] leave
  /// the store.
  Future<void> releaseDone() async {
    if (_done.isEmpty) return;
    final done = {..._done};
    final songs = store.readSongs();
    final kept = [
      for (final song in songs)
        if (!done.contains(song['ytid'])) song,
    ];
    if (kept.length != songs.length) await store.writeSongs(kept);
    _done.removeAll(done);
    pending.value = _count(kept);
  }

  /// Runs [download] for [song], once at a time per song, keeping it in the
  /// store until it is done. [smart] marks a smart download.
  Future<bool> track(
    Object? song,
    Future<bool> Function() download, {
    bool smart = false,
  }) {
    final id = _songId(song);
    if (id == null) return download();
    final running = _running[id];
    if (running != null) return running;

    final cancelled = downloadCancelCheck();
    final future = () async {
      await _remember(song! as Map, smart: smart);
      var ok = false;
      var skipped = false;
      try {
        final limiter = slots;
        if (limiter == null) {
          ok = await download();
        } else {
          final result = await limiter.run(
            download,
            stillWanted: () => !cancelled(),
          );
          skipped = result == null;
          ok = result ?? false;
        }
      } catch (_) {
        ok = false;
      }
      if (skipped) {
        await _drop(id);
      } else {
        await _finish(id, ok);
      }
      return ok;
    }();
    _running[id] = future;
    return future.whenComplete(() => _running.remove(id));
  }

  /// Starts again the songs and playlists left by a previous launch, one
  /// song at a time. [download] is the app's download, which calls [track]
  /// (a song marked `smart` should be downloaded as one); [isDone] says whether
  /// a song is already downloaded; [canContinue] stops the loop (offline
  /// mode turned on); [onPlaylistDone] marks a playlist offline.
  Future<int> resume({
    required Future<bool> Function(Map<String, dynamic> song) download,
    required bool Function(String id) isDone,
    bool Function()? canContinue,
    void Function(Map<String, dynamic> playlist)? onPlaylistDone,
  }) async {
    if (_resuming) return 0;
    _resuming = true;
    var started = 0;
    try {
      final playlists = [...store.readPlaylists()];
      final queue = <Map<String, dynamic>>[
        ...store.readSongs(),
        for (final playlist in playlists)
          for (final song in (playlist['list'] as List? ?? const []))
            if (song is Map) {...queueableSong(song), 'fromPlaylist': true},
      ];
      final seen = <String>{};
      for (final song in queue) {
        if (canContinue != null && !canContinue()) return started;
        final id = _songId(song);
        if (id == null || !seen.add(id)) continue;
        if (isDone(id)) {
          // Already in the saved list of downloads.
          await _finish(id, true, hold: false);
          continue;
        }
        started++;
        // [download] goes through [track] itself (Musify's download is
        // wrapped), which keeps the song in the store until it is done.
        await download(song);
      }
      for (final playlist in playlists) {
        final songs = playlist['list'] as List? ?? const [];
        final allDone = songs.every((s) {
          final id = _songId(s);
          return id == null || isDone(id);
        });
        if (allDone) onPlaylistDone?.call(playlist);
        await forgetPlaylist(playlist['ytid']?.toString() ?? '');
      }
      return started;
    } finally {
      _resuming = false;
    }
  }

  /// Keeps [playlist] until [forgetPlaylist], so a download stopped halfway
  /// goes on at the next launch.
  Future<void> rememberPlaylist(Map playlist) async {
    final id = playlist['ytid']?.toString();
    if (id == null || id.isEmpty) return;
    final list = playlist['list'];
    final kept = {
      for (final key in const ['ytid', 'title', 'image', 'source', 'isAlbum'])
        if (playlist[key] is String || playlist[key] is bool)
          key: playlist[key],
      'list': [
        if (list is List)
          for (final song in list)
            if (song is Map && _songId(song) != null) queueableSong(song),
      ],
    };
    final playlists = [
      for (final p in store.readPlaylists())
        if (p['ytid'] != id) p,
      kept,
    ];
    await store.writePlaylists(playlists);
  }

  Future<void> forgetPlaylist(String id) async {
    final playlists = store.readPlaylists();
    if (!playlists.any((p) => p['ytid'] == id)) return;
    await store.writePlaylists([
      for (final p in playlists)
        if (p['ytid'] != id) p,
    ]);
  }

  /// Song maps of the songs waiting in the store.
  List<Map<String, dynamic>> get waiting => store.readSongs();

  /// A song cancelled before its turn leaves the store.
  Future<void> _drop(String id) async {
    final songs = store.readSongs();
    final kept = [
      for (final song in songs)
        if (song['ytid'] != id) song,
    ];
    if (kept.length != songs.length) await store.writeSongs(kept);
    pending.value = _count(kept);
  }

  Future<void> _remember(Map song, {required bool smart}) async {
    final id = _songId(song)!;
    _done.remove(id);
    final songs = store.readSongs();
    final index = songs.indexWhere((s) => s['ytid'] == id);
    final previous = index == -1 ? null : songs[index];
    final entry = {
      ...queueableSong(song),
      'attempts': previous?['attempts'] is int ? previous!['attempts'] : 0,
      'addedAt': previous?['addedAt'] ?? DateTime.now().millisecondsSinceEpoch,
      if (smart || previous?['smart'] == true) 'smart': true,
    };
    final updated = [...songs];
    if (index == -1) {
      updated.add(entry);
    } else {
      updated[index] = entry;
    }
    await store.writeSongs(updated);
    pending.value = _count(updated);
  }

  Future<void> _finish(String id, bool ok, {bool hold = true}) async {
    if (ok && hold && holdDone) {
      // Leaves the store with the next write of the list of downloads.
      _done.add(id);
      pending.value = _count(store.readSongs());
      return;
    }
    final songs = store.readSongs();
    final updated = <Map<String, dynamic>>[];
    for (final song in songs) {
      if (song['ytid'] != id) {
        updated.add(song);
        continue;
      }
      if (ok) continue;
      final attempts = (song['attempts'] is int ? song['attempts'] as int : 0);
      if (attempts + 1 < maxAttempts) {
        updated.add({...song, 'attempts': attempts + 1});
      }
    }
    if (updated.length != songs.length ||
        !listEquals(
          updated.map((s) => s['attempts']).toList(),
          songs.map((s) => s['attempts']).toList(),
        )) {
      await store.writeSongs(updated);
    }
    pending.value = _count(updated);
  }
}
