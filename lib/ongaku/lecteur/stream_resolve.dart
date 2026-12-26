/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1: how a song's stream manifest is looked up (YouTube,
/// « Utiliser un proxy » off), built for slow devices.
///
/// What Musify did (`getManifestWithFallback`, lib/constants/clients.dart):
/// each client (visionOS, then Android) had 30 s; a client that timed out
/// was abandoned while its request kept running, and the next client
/// started from zero. Each lookup (the song, the 3 songs ahead, the
/// crossfade, a fresh stream after an error) ran on its own, so the same
/// song could be looked up two or three times at once. On the owner's
/// Android TV the songs failed one after the other and the recovery
/// stopped the queue after 22 seconds.
///
/// Here:
/// * **Adaptive time limit** ([ResolvePace]): the time a lookup gets
///   follows the device's recent lookups (3 times the median, between a
///   floor and a ceiling), more generous on a TV or a low-RAM device.
/// * **No work thrown away**: when the first client is slow, the second one
///   starts beside it and the first answer wins; the slow request is still
///   used if it arrives first. Only the whole lookup has a hard limit.
/// * **Watch page**: youtube_explode reads the video's web page first. When
///   that page says « unavailable » (a consent or bot-check page has no
///   video in it), the player API is asked once more without the page.
/// * **Too many requests** (Breeze 3.3): when YouTube limits the watch
///   pages, every client is asked without one, and the songs ahead wait
///   ([BreezeYoutubeCalm]).
/// * **One lookup per song** ([BreezeStreamResolver.shared]): the song
///   playing, the songs ahead and the crossfade share the same lookup.
/// * **Songs ahead wait their turn** ([breezeBackgroundResolve]): on a slow
///   device one at a time (two elsewhere), never in the way of the song
///   asked for now.
/// * **Why it failed** ([ResolveFailureKind]): « slow » (time limit),
///   « network », « blocked » (bot check, rate limit) or « unplayable »
///   (YouTube says so). The recovery retries the first three.
/// * One log line per failure: kind, stage, exception type, time, client,
///   network type; never an id, a title or a URL.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/lecteur/playback_device.dart';
import 'package:musify/ongaku/lecteur/youtube_calm.dart';
import 'package:musify/ongaku/storage/storage_settings.dart' show ondeaNetwork;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Why a lookup failed. Every kind but [unplayable] is worth another try.
enum ResolveFailureKind {
  /// The time limit ran out: the device or the network is slow.
  slow,

  /// No connection, DNS, TLS, an HTTP error, a broken page.
  network,

  /// YouTube asks to prove « not a bot » or limits the requests.
  blocked,

  /// YouTube says the video cannot be played (deleted, private, region...).
  unplayable;

  /// Worth trying again a little later.
  bool get transient => this != unplayable;
}

/// One failed lookup, as kept for the recovery and the log.
@immutable
class ResolveFailure {
  const ResolveFailure({
    required this.kind,
    required this.at,
    required this.cause,
    required this.elapsed,
    this.client,
    this.hint,
  });

  final ResolveFailureKind kind;
  final DateTime at;

  /// Exception type only (no message: it can hold the id).
  final String cause;
  final Duration elapsed;

  /// YouTube client name (VISION_OS, ANDROID).
  final String? client;

  /// What the watch page looked like (consent, bot-check...).
  final String? hint;
}

/// Time limits of one lookup.
@immutable
class ResolveTimeouts {
  const ResolveTimeouts({required this.soft, required this.hard});

  /// After this the next client starts beside the first.
  final Duration soft;

  /// The whole lookup gives up after this.
  final Duration hard;

  @override
  String toString() => 'soft=${soft.inSeconds}s hard=${hard.inSeconds}s';
}

/// Recent lookup times of this device, for the time limits.
class ResolvePace {
  ResolvePace({this.keep = 8});

  final int keep;
  final _samples = ListQueue<int>();

  /// A lookup that worked, in [elapsed].
  void record(Duration elapsed) => _add(elapsed.inMilliseconds);

  /// A lookup that ran out of time: counts as at least [limit].
  void recordTimeout(Duration limit) => _add(limit.inMilliseconds);

  void _add(int ms) {
    _samples.addLast(ms);
    while (_samples.length > keep) {
      _samples.removeFirst();
    }
  }

  /// Median of the recent lookups, null before the first.
  Duration? get median {
    if (_samples.isEmpty) return null;
    final sorted = _samples.toList()..sort();
    return Duration(milliseconds: sorted[sorted.length ~/ 2]);
  }

  /// The limits for the next lookup. Phones: 10 to 30 s per client (30 s
  /// is Musify's), 20 s before any measure, 60 s in all (Musify's worst
  /// case, two clients of 30 s). Slow devices (TV, low RAM): 20 to 45 s,
  /// 35 s before any measure, 90 s in all.
  ResolveTimeouts timeouts({
    required bool slow,
    Duration phoneCeiling = const Duration(seconds: 30),
  }) {
    final floor = Duration(seconds: slow ? 20 : 10);
    final ceiling = slow ? const Duration(seconds: 45) : phoneCeiling;
    final first = Duration(seconds: slow ? 35 : 20);
    final hard = Duration(seconds: slow ? 90 : phoneCeiling.inSeconds * 2);
    final measured = median;
    var soft = measured == null ? first : measured * 3;
    if (soft < floor) soft = floor;
    if (soft > ceiling) soft = ceiling;
    return ResolveTimeouts(soft: soft, hard: hard);
  }

  @visibleForTesting
  void clear() => _samples.clear();
}

/// Marks the lookups run by [action] as « songs ahead »: they wait their
/// turn and never delay the song asked for now.
Future<T> breezeBackgroundResolve<T>(Future<T> Function() action) =>
    runZoned(action, zoneValues: {_backgroundKey: true});

const _backgroundKey = #breezeBackgroundResolve;

bool get _inBackground => Zone.current[_backgroundKey] == true;

/// How many songs ahead Musify looks up: one on a slow device.
int breezePreloadLookahead(int musify) =>
    BreezePlaybackDevice.slow ? 1 : musify;

/// Time Musify waits for a song to load in the player: 45 s on a slow
/// device instead of 30.
Duration breezeTransitionTimeout(Duration musify) =>
    BreezePlaybackDevice.slow && musify < const Duration(seconds: 45)
    ? const Duration(seconds: 45)
    : musify;

/// One fetch of a manifest with one client.
typedef ManifestFetch<T> = Future<T> Function(
  YoutubeApiClient client, {
  required bool watchPage,
});

/// The result of [resolveWithClients]: the manifest and its client.
typedef ResolvedManifest<T> = ({T value, YoutubeApiClient client});

/// Lookup with [clients] in order, as described in the library comment:
/// the next client starts after [ResolveTimeouts.soft] or at once after a
/// failure, the first usable answer wins (a slow client is not thrown
/// away), the watch page is left out once when it was the problem, and
/// the whole lookup ends with a [TimeoutException] after
/// [ResolveTimeouts.hard].
///
/// Errors are thrown as a [ResolveError] that says the kind.
Future<ResolvedManifest<T>> resolveWithClients<T>({
  required List<YoutubeApiClient> clients,
  required ManifestFetch<T> fetch,
  required ResolveTimeouts timeouts,
  required bool Function(T value) usable,
  void Function(String line)? log,
}) {
  assert(clients.isNotEmpty, 'at least one client');
  final done = Completer<ResolvedManifest<T>>();
  final errors = <(YoutubeApiClient, Object)>[];
  final watch = Stopwatch()..start();
  var next = 0;
  var running = 0;
  var withoutPage = 0;
  Timer? softTimer;
  late final Timer hardTimer;

  void finish() {
    softTimer?.cancel();
    hardTimer.cancel();
  }

  void fail() {
    if (done.isCompleted) return;
    finish();
    done.completeError(ResolveError.from(errors, watch.elapsed));
  }

  late void Function(YoutubeApiClient client, {required bool watchPage}) run;

  void afterFailure() {
    if (done.isCompleted) return;
    if (next < clients.length) {
      run(clients[next++], watchPage: true);
      return;
    }
    if (running > 0) return; // a slower client may still answer
    final pageFailed = errors.any((e) => isWatchPageFailure(e.$2));
    // Breeze 3.3: pages limited for this address: every client may still
    // answer without one. Otherwise the first alone, once.
    final limited = errors.any((e) => e.$2 is WatchPageRefusedException);
    if (pageFailed && withoutPage < (limited ? clients.length : 1)) {
      log?.call('watch page refused, player API without it');
      run(clients[withoutPage++], watchPage: false);
      return;
    }
    fail();
  }

  run = (client, {required watchPage}) {
    running++;
    Future<T>.sync(() => fetch(client, watchPage: watchPage)).then(
      (value) {
        running--;
        if (done.isCompleted) return;
        if (!usable(value)) {
          errors.add((client, VideoUnavailableException('No audio streams')));
          afterFailure();
          return;
        }
        finish();
        done.complete((value: value, client: client));
      },
      onError: (Object error, StackTrace _) {
        running--;
        if (done.isCompleted) return;
        errors.add((client, error));
        afterFailure();
      },
    );
    softTimer?.cancel();
    softTimer = Timer(timeouts.soft, () {
      if (done.isCompleted || next >= clients.length) return;
      log?.call(
        'slow client, next one beside it (${timeouts.soft.inSeconds}s)',
      );
      run(clients[next++], watchPage: true);
    });
  };

  hardTimer = Timer(timeouts.hard, () {
    if (done.isCompleted) return;
    errors.add((clients.first, TimeoutException('lookup', timeouts.hard)));
    fail();
  });
  run(clients[next++], watchPage: true);
  return done.future;
}

/// The watch page itself failed (the player API was not asked, or answered
/// with the page's cookies only).
bool isWatchPageFailure(Object error) =>
    error is WatchPageUnavailableException ||
    error is WatchPageRefusedException ||
    (error is TransientFailureException &&
        error.message.contains('watch page'));

/// What a single error says about the lookup.
ResolveFailureKind classifyResolveError(Object error) {
  if (error is TimeoutException) return ResolveFailureKind.slow;
  if (error is WatchPageUnavailableException) {
    return error.hint == 'bot-check' || error.hint == 'consent'
        ? ResolveFailureKind.blocked
        : ResolveFailureKind.network;
  }
  if (error is VideoRequiresPurchaseException) {
    return ResolveFailureKind.unplayable;
  }
  if (error is VideoUnplayableException) {
    final text = error.message.toLowerCase();
    // Breeze 3.3: about this song only (« Sign in to confirm your age »).
    if (text.contains('confirm your age')) {
      return ResolveFailureKind.unplayable;
    }
    if (text.contains('not a bot') ||
        text.contains('sign in to confirm') ||
        text.contains('unusual traffic')) {
      return ResolveFailureKind.blocked;
    }
    return ResolveFailureKind.unplayable;
  }
  if (error is RequestLimitExceededException) {
    return ResolveFailureKind.blocked;
  }
  if (error is YoutubeExplodeException) {
    // TransientFailure, FatalFailure (HTTP status), a 403 on the stream.
    return ResolveFailureKind.network;
  }
  if (error is SocketException ||
      error is HandshakeException ||
      error is TlsException ||
      error is HttpException ||
      error is http.ClientException ||
      error is OSError) {
    return ResolveFailureKind.network;
  }
  return ResolveFailureKind.unplayable;
}

/// A failed lookup: every client's error, and what they mean together.
class ResolveError implements Exception {
  ResolveError(this.kind, this.errors, this.elapsed);

  /// YouTube saying « unplayable » wins (it is the authority on the
  /// video); then a time limit (slow); then the rest. Breeze 3.3: while it
  /// limits the watch pages, its « unplayable » says nothing of the video.
  factory ResolveError.from(
    List<(YoutubeApiClient, Object)> errors,
    Duration elapsed,
  ) {
    final kinds = [for (final e in errors) classifyResolveError(e.$2)];
    final ResolveFailureKind kind;
    if (errors.any((e) => e.$2 is WatchPageRefusedException)) {
      kind = ResolveFailureKind.blocked;
    } else if (kinds.contains(ResolveFailureKind.unplayable)) {
      kind = ResolveFailureKind.unplayable;
    } else if (kinds.contains(ResolveFailureKind.slow)) {
      kind = ResolveFailureKind.slow;
    } else if (kinds.contains(ResolveFailureKind.blocked)) {
      kind = ResolveFailureKind.blocked;
    } else {
      kind = ResolveFailureKind.network;
    }
    return ResolveError(kind, List.unmodifiable(errors), elapsed);
  }

  final ResolveFailureKind kind;
  final List<(YoutubeApiClient, Object)> errors;
  final Duration elapsed;

  /// The error that decided [kind].
  (YoutubeApiClient, Object)? get decisive {
    for (final e in errors.reversed) {
      if (classifyResolveError(e.$2) == kind) return e;
    }
    return errors.isEmpty ? null : errors.last;
  }

  /// The watch page hint, when a watch page failed.
  String? get hint {
    for (final e in errors) {
      final error = e.$2;
      if (error is WatchPageUnavailableException) return error.hint;
    }
    return null;
  }

  @override
  String toString() =>
      'ResolveError(${kind.name}, ${errors.map((e) => e.$2.runtimeType).join(', ')})';
}

/// The app's lookups: time limits, sharing, turns and failure records.
class BreezeStreamResolver {
  BreezeStreamResolver({
    bool Function()? slow,
    String Function()? network,
    DateTime Function()? clock,
    void Function(String line)? log,
  }) : _slow = slow ?? (() => BreezePlaybackDevice.slow),
       _network = network ?? _networkName,
       _clock = clock ?? DateTime.now,
       _log = log ?? logger.log;

  static BreezeStreamResolver instance = BreezeStreamResolver();

  final bool Function() _slow;
  final String Function() _network;
  final DateTime Function() _clock;
  final void Function(String line) _log;

  final pace = ResolvePace();
  final _inFlight = <String, Future<Object?>>{};
  final _failures = <String, ResolveFailure>{};
  final _streams = <String, String>{};
  final _waiting = Queue<Completer<void>>();
  var _backgroundRunning = 0;

  static String _networkName() => ondeaNetwork.value?.kind.name ?? 'unknown';

  /// Songs ahead looked up at the same time.
  int get backgroundLimit => _slow() ? 1 : 2;

  /// Current limits (also for callers that wait on a lookup).
  ResolveTimeouts timeouts({
    Duration phoneCeiling = const Duration(seconds: 30),
  }) => pace.timeouts(slow: _slow(), phoneCeiling: phoneCeiling);

  /// Lookups running now (tests, logs).
  int get inFlight => _inFlight.length;

  /// Runs [lookup] for [songId], or joins the one already running. Songs
  /// ahead ([breezeBackgroundResolve]) wait for a free turn first.
  Future<T> shared<T>(String songId, Future<T> Function() lookup) async {
    final running = _inFlight[songId];
    if (running != null) return await running as T;
    if (!_inBackground) return _start(songId, lookup);
    await _takeTurn();
    try {
      final again = _inFlight[songId];
      if (again != null) return await again as T;
      return await _start(songId, lookup);
    } finally {
      _giveTurn();
    }
  }

  Future<T> _start<T>(String songId, Future<T> Function() lookup) {
    final future = Future<T>.sync(lookup);
    _inFlight[songId] = future;
    void forget() {
      if (identical(_inFlight[songId], future)) _inFlight.remove(songId);
    }

    future.then((_) => forget(), onError: (Object _) => forget());
    return future;
  }

  Future<void> _takeTurn() async {
    if (_backgroundRunning < backgroundLimit) {
      _backgroundRunning++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  void _giveTurn() {
    if (_waiting.isNotEmpty && _backgroundRunning <= backgroundLimit) {
      _waiting.removeFirst().complete(); // the turn passes on
      return;
    }
    _backgroundRunning--;
  }

  /// Looks up [songId]'s manifest with [clients] (the app's YouTube
  /// clients), with this device's limits. Records the time on success, the
  /// failure otherwise, and throws a [ResolveError].
  Future<ResolvedManifest<T>> resolve<T>(
    String songId, {
    required List<YoutubeApiClient> clients,
    required ManifestFetch<T> fetch,
    required bool Function(T value) usable,
    Duration phoneCeiling = const Duration(seconds: 30),
  }) async {
    if (_inBackground && BreezeYoutubeCalm.on) {
      // Breeze 3.3: nobody waits for a song ahead; not a failure of it.
      throw ResolveError(ResolveFailureKind.blocked, const [], Duration.zero);
    }
    final limits = timeouts(phoneCeiling: phoneCeiling);
    final watch = Stopwatch()..start();
    final notes = <String>[];
    try {
      final result = await resolveWithClients<T>(
        clients: clients,
        fetch: fetch,
        timeouts: limits,
        usable: usable,
        log: notes.add,
      );
      pace.record(watch.elapsed);
      _failures.remove(songId);
      BreezeYoutubeCalm.served();
      if (notes.isNotEmpty || watch.elapsed > limits.soft) {
        _log(
          'Breeze resolve: ok client=${_clientName(result.client)} '
          'ms=${watch.elapsedMilliseconds} $limits '
          'net=${_network()} slow=${_slow()} ${notes.join('; ')}',
        );
      }
      return result;
    } on ResolveError catch (error) {
      if (error.kind == ResolveFailureKind.slow) {
        pace.recordTimeout(limits.hard);
      }
      if (error.kind == ResolveFailureKind.blocked) BreezeYoutubeCalm.refused();
      final decisive = error.decisive;
      final failure = ResolveFailure(
        kind: error.kind,
        at: _clock(),
        cause: decisive == null ? 'none' : '${decisive.$2.runtimeType}',
        elapsed: watch.elapsed,
        client: decisive == null ? null : _clientName(decisive.$1),
        hint: error.hint,
      );
      _remember(songId, failure);
      _log(
        'Breeze resolve: failed stage=resolve kind=${failure.kind.name} '
        'cause=${failure.cause} client=${failure.client} '
        'ms=${failure.elapsed.inMilliseconds} $limits net=${_network()} '
        'slow=${_slow()} tries=${error.errors.length}'
        '${failure.hint == null ? '' : ' page=${failure.hint}'}'
        '${notes.isEmpty ? '' : ' ${notes.join('; ')}'}',
      );
      rethrow;
    }
  }

  void _remember(String songId, ResolveFailure failure) {
    _failures.remove(songId);
    _failures[songId] = failure;
    while (_failures.length > 32) {
      _failures.remove(_failures.keys.first);
    }
  }

  /// The last failed lookup of [songId], if it is recent.
  ResolveFailure? failureOf(
    String? songId, {
    Duration within = const Duration(minutes: 3),
  }) {
    if (songId == null) return null;
    final failure = _failures[songId];
    if (failure == null) return null;
    if (_clock().difference(failure.at) > within) return null;
    return failure;
  }

  /// Notes the stream chosen for [songId] (itag and container, for logs).
  void noteStream(String songId, String description) {
    _streams.remove(songId);
    _streams[songId] = description;
    while (_streams.length > 32) {
      _streams.remove(_streams.keys.first);
    }
  }

  /// The stream chosen for [songId], as noted.
  String? streamOf(String? songId) => songId == null ? null : _streams[songId];

  /// Network type name for the log.
  String get networkName => _network();

  static String _clientName(YoutubeApiClient client) {
    final name = client.payload['context']?['client']?['clientName'];
    return name is String ? name : 'unknown';
  }

  @visibleForTesting
  void debugReset() {
    pace.clear();
    _inFlight.clear();
    _failures.clear();
    _streams.clear();
    _waiting.clear();
    _backgroundRunning = 0;
  }
}

/// `Breeze 3.1.1` hook of `_fetchStreamManifest` (common_services.dart):
/// one lookup per song at a time, songs ahead in turn.
Future<StreamManifest?> breezeSharedManifest(
  String songId,
  Future<StreamManifest?> Function() lookup,
) => BreezeStreamResolver.instance.shared(songId, lookup);

/// `Breeze 3.1.1` hook: the direct lookup (no proxy) of [songId] with the
/// app's clients ([fallbackClients]) and this device's limits. Musify's
/// own 30 s stays the phones' ceiling ([phoneCeiling]).
Future<StreamManifest> breezeResolveManifest(
  YoutubeExplode yt,
  String songId, {
  required Duration phoneCeiling,
}) async {
  final result = await BreezeStreamResolver.instance.resolve<StreamManifest>(
    songId,
    clients: fallbackClients,
    phoneCeiling: phoneCeiling,
    fetch: (client, {required watchPage}) => yt.videos.streams.getManifest(
      songId,
      ytClients: [client],
      requireWatchPage: watchPage,
    ),
    usable: (manifest) => manifest.audioOnly.isNotEmpty,
  );
  rememberStreamClient(songId, result.client);
  return result.value;
}

/// `Breeze 3.1.1` hook of `fetchBestAudioStream`: the stream chosen, for
/// the logs (itag, container, codec, bitrate; no URL).
void breezeNoteStream(String songId, AudioOnlyStreamInfo stream) =>
    BreezeStreamResolver.instance.noteStream(
      songId,
      'itag=${stream.tag} ${stream.container.name} ${stream.audioCodec} '
      '${stream.bitrate.kiloBitsPerSecond.round()}kbps',
    );
