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
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/import/track_matcher.dart' show MatchResult;
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_readers.dart';
import 'package:musify/ongaku/transfert/transfer_store.dart';

/// Looks songs up on YouTube Music (`matchTracks` of `track_matcher.dart`).
typedef TrackMatcher = Future<MatchResult> Function(
  List<ImportedTrack> tracks, {
  required void Function(int done, int total) onProgress,
});

/// Where transferred playlists go: the library's own playlists.
abstract class TransferLibrary {
  /// Creates a playlist with [songs] and returns its id.
  String create(String name, String? image, List<Map<String, dynamic>> songs);

  /// Adds the songs [playlistId] does not have yet; returns how many.
  int addSongs(String playlistId, List<Map<String, dynamic>> songs);

  /// Whether the playlist is still in the library.
  bool exists(String playlistId);
}

enum TransferStage {
  /// In line behind another import.
  waiting,

  /// Following a short link.
  resolving,

  /// Reading the playlist from its service.
  reading,

  /// Looking each song up on YouTube Music.
  matching,

  /// Writing the playlist into the library.
  saving,

  /// Already transferred: waits for "Mettre à jour" or "Ignorer".
  known,
  done,
  failed,
  cancelled,
}

enum TransferOrigin { share, clipboard, link, file }

enum SubmitResult {
  /// A new import, in line.
  added,

  /// The same playlist is already being imported: nothing added.
  alreadyQueued,

  /// Transferred before: the card asks whether to update it (or nothing
  /// happens at all when asked to stay quiet).
  alreadyImported,
}

/// One playlist being transferred. The fields change as it goes; the queue
/// notifies its listeners after each change.
class TransferJob {
  TransferJob._(this.id, this.link, this.origin, [this.source])
    : name = source?.name;

  final int id;
  final TransferOrigin origin;

  /// The shared link, then the playlist it leads to once followed.
  PlaylistLink link;

  /// Breeze 3.2: the playlist itself when it is already read (a file).
  final TransferSource? source;
  TransferStage stage = TransferStage.waiting;

  /// Add the new songs to the playlist made last time instead of making a
  /// new one.
  bool update = false;

  String? name;
  String? image;

  /// Songs in the source playlist, songs looked up so far, songs found.
  int total = 0;
  int searched = 0;
  int found = 0;

  /// Songs YouTube Music did not have.
  List<ImportedTrack> missing = const [];

  /// YouTube stopped answering: the rest was not looked up.
  bool rateLimited = false;
  ImportError? error;

  /// The library playlist made or updated.
  String? playlistId;

  /// Songs added by an update.
  int added = 0;

  bool _cancelled = false;

  bool get active => switch (stage) {
    TransferStage.waiting ||
    TransferStage.resolving ||
    TransferStage.reading ||
    TransferStage.matching ||
    TransferStage.saving => true,
    _ => false,
  };

  bool get finished => switch (stage) {
    TransferStage.done ||
    TransferStage.failed ||
    TransferStage.cancelled => true,
    _ => false,
  };

  /// Between 0 and 1 while songs are looked up, null before.
  double? get progress => stage == TransferStage.matching && total > 0
      ? (searched / total).clamp(0.0, 1.0)
      : null;
}

/// The playlists shared to Ondéa, imported one after the other: a second
/// share while the first is running waits in line, the same playlist shared
/// twice is imported once, and a playlist imported before is offered as an
/// update.
class TransferQueue extends ChangeNotifier {
  TransferQueue({
    required this.reader,
    required this.matcher,
    required this.library,
    required this.store,
    required this.fallbackName,
    this.chunkSize = 36,
  });

  final TransferReader reader;
  final TrackMatcher matcher;
  final TransferLibrary library;
  final TransferStore store;

  /// Name of a playlist whose service gives none.
  final String Function(PlaylistLink link) fallbackName;

  /// Songs looked up between two updates of the found count.
  final int chunkSize;

  final _jobs = <TransferJob>[];
  var _nextId = 0;
  var _pumping = false;
  Future<void>? _running;

  List<TransferJob> get jobs => List.unmodifiable(_jobs);

  bool get isRunning => _jobs.any((job) => job.active);

  /// Resolves once every import in line has ended (tests).
  Future<void> get idle async {
    while (_running != null) {
      await _running;
    }
  }

  /// The previous transfer of [key], if its playlist is still in the
  /// library.
  TransferRecord? knownRecord(String key) {
    final record = store.record(key);
    if (record == null || !library.exists(record.playlistId)) return null;
    return record;
  }

  /// Whether [link] is being imported or was imported before.
  bool knows(PlaylistLink link) =>
      _activeWith(link.key, except: null) != null ||
      knownRecord(link.key) != null;

  TransferJob? _activeWith(String key, {required TransferJob? except}) {
    for (final job in _jobs) {
      if (job != except &&
          (job.active || job.stage == TransferStage.known) &&
          job.link.key == key) {
        return job;
      }
    }
    return null;
  }

  /// Puts [link] in line. With [quietIfKnown] (a share received again when
  /// the app restarts), a playlist imported before is left alone. [source]:
  /// a playlist already read (a file), which no service is asked for.
  SubmitResult submit(
    PlaylistLink link, {
    TransferOrigin origin = TransferOrigin.share,
    bool quietIfKnown = false,
    TransferSource? source,
  }) {
    if (_activeWith(link.key, except: null) != null) {
      return SubmitResult.alreadyQueued;
    }
    final known = link.short ? null : knownRecord(link.key);
    if (known != null && quietIfKnown) return SubmitResult.alreadyImported;
    // The same playlist's finished card makes room for the new one.
    _jobs.removeWhere((job) => job.finished && job.link.key == link.key);
    final job = TransferJob._(_nextId++, link, origin, source);
    if (known != null) _markKnown(job, known);
    _jobs.add(job);
    notifyListeners();
    _start();
    return known != null ? SubmitResult.alreadyImported : SubmitResult.added;
  }

  void _markKnown(TransferJob job, TransferRecord record) {
    job
      ..stage = TransferStage.known
      ..name = record.name
      ..playlistId = record.playlistId;
  }

  /// "Mettre à jour": adds the playlist's new songs to the one made before.
  void confirmUpdate(TransferJob job) {
    if (job.stage != TransferStage.known || !_jobs.contains(job)) return;
    job
      ..update = true
      ..stage = TransferStage.waiting;
    notifyListeners();
    _start();
  }

  /// "Réessayer" after a failure.
  void retry(TransferJob job) {
    if (job.stage != TransferStage.failed || !_jobs.contains(job)) return;
    if (_activeWith(job.link.key, except: job) != null) return;
    job
      ..stage = TransferStage.waiting
      ..error = null
      ..rateLimited = false
      ..searched = 0
      ..found = 0
      .._cancelled = false;
    notifyListeners();
    _start();
  }

  /// Stops [job]: removed when it had not started, stopped after the songs
  /// being looked up otherwise (nothing is saved).
  void cancel(TransferJob job) {
    if (!_jobs.contains(job)) return;
    if (job.stage == TransferStage.waiting ||
        job.stage == TransferStage.known) {
      _jobs.remove(job);
      notifyListeners();
      return;
    }
    if (job.active) job._cancelled = true;
  }

  /// Removes a finished import from the list.
  void dismiss(TransferJob job) {
    if (job.active) return;
    if (_jobs.remove(job)) notifyListeners();
  }

  /// Removes every import that is not running or in line.
  void clearFinished() {
    final before = _jobs.length;
    _jobs.removeWhere((job) => !job.active);
    if (_jobs.length != before) notifyListeners();
  }

  void _start() {
    if (_pumping) return;
    _pumping = true;
    final run = _pump();
    _running = run;
    unawaited(
      run.whenComplete(() {
        if (identical(_running, run)) _running = null;
      }),
    );
  }

  Future<void> _pump() async {
    while (true) {
      final next = _jobs
          .where((job) => job.stage == TransferStage.waiting)
          .firstOrNull;
      if (next == null) {
        // Cleared in the same step as the last look: a job added from
        // now on starts a new round.
        _pumping = false;
        return;
      }
      await _run(next);
    }
  }

  void _set(TransferJob job, TransferStage stage) {
    job.stage = stage;
    notifyListeners();
  }

  Future<void> _run(TransferJob job) async {
    try {
      if (job.link.short) {
        _set(job, TransferStage.resolving);
        final resolved = await reader.resolve(job.link);
        job.link = resolved;
        // Now that the playlist is known: the same one shared twice.
        if (_activeWith(resolved.key, except: job) != null) {
          _jobs.remove(job);
          notifyListeners();
          return;
        }
        _jobs.removeWhere(
          (other) =>
              other != job && other.finished && other.link.key == resolved.key,
        );
        final known = knownRecord(resolved.key);
        if (known != null && !job.update) {
          _markKnown(job, known);
          notifyListeners();
          return;
        }
      }
      if (job._cancelled) return _set(job, TransferStage.cancelled);

      final TransferSource source;
      if (job.source case final read?) {
        source = read;
      } else {
        _set(job, TransferStage.reading);
        source = await reader.read(job.link);
      }
      if (job._cancelled) return _set(job, TransferStage.cancelled);
      final record = job.update ? knownRecord(job.link.key) : null;
      final name = source.name?.trim();
      job
        ..name =
            record?.name ??
            (name == null || name.isEmpty ? fallbackName(job.link) : name)
        // A web page names the cover: https only (Musify opens paths).
        ..image = ondeaSafeCoverUrl(source.image)
        ..total = source.total;

      final List<Map<String, dynamic>> songs;
      if (source.songs != null) {
        songs = source.songs!;
        job
          ..searched = songs.length
          ..found = songs.length;
      } else {
        _set(job, TransferStage.matching);
        songs = await _match(job, source.tracks);
      }
      if (job._cancelled) return _set(job, TransferStage.cancelled);
      if (songs.isEmpty) {
        job.error = job.rateLimited
            ? ImportError.network
            : ImportError.privateOrEmpty;
        return _set(job, TransferStage.failed);
      }

      _set(job, TransferStage.saving);
      final String playlistId;
      if (record != null) {
        playlistId = record.playlistId;
        job.added = library.addSongs(playlistId, songs);
      } else {
        playlistId = library.create(job.name!, job.image, songs);
      }
      job.playlistId = playlistId;
      await store.saveRecord(
        TransferRecord(
          key: job.link.key,
          playlistId: playlistId,
          name: job.name!,
          service: job.link.service,
          at: DateTime.now(),
          found: job.found,
          total: job.total,
        ),
      );
      _set(job, TransferStage.done);
    } on PlaylistImportException catch (e) {
      job.error = e.error;
      _set(job, TransferStage.failed);
    } catch (e) {
      debugPrint('Breeze transfer: ${e.runtimeType}');
      job.error = ImportError.network;
      _set(job, TransferStage.failed);
    }
  }

  /// Looks the songs up [chunkSize] at a time, so the found count moves as
  /// it goes; stops early when cancelled or when YouTube rate-limits.
  Future<List<Map<String, dynamic>>> _match(
    TransferJob job,
    List<ImportedTrack> tracks,
  ) async {
    final found = <Map<String, dynamic>>[];
    final missing = <ImportedTrack>[];
    for (var start = 0; start < tracks.length; start += chunkSize) {
      if (job._cancelled) break;
      final chunk = tracks.sublist(
        start,
        math.min(start + chunkSize, tracks.length),
      );
      final result = await matcher(
        chunk,
        onProgress: (done, total) {
          final share = total <= 0 ? 1.0 : (done / total).clamp(0.0, 1.0);
          job.searched = start + (chunk.length * share).round();
          notifyListeners();
        },
      );
      found.addAll(result.found);
      missing.addAll(result.missing);
      job
        ..found = found.length
        ..searched = start + chunk.length;
      notifyListeners();
      if (result.rateLimited) {
        job.rateLimited = true;
        missing.addAll(tracks.skip(start + chunk.length));
        break;
      }
    }
    job.missing = missing;
    return found;
  }
}
