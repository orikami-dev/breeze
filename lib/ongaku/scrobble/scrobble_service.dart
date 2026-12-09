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
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/scrobble/lastfm_client.dart';
import 'package:musify/ongaku/scrobble/listenbrainz_client.dart';
import 'package:musify/ongaku/scrobble/scrobble_errors.dart';
import 'package:musify/ongaku/scrobble/scrobble_queue.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';

export 'package:musify/ongaku/scrobble/scrobble_queue.dart'
    show ScrobbleService;

/// First wait after a failed send; it doubles up to [scrobbleMaxBackoff].
const scrobbleFirstBackoff = Duration(seconds: 30);
const scrobbleMaxBackoff = Duration(minutes: 30);

/// Breeze 2.1: sends what is played to ListenBrainz and Last.fm.
///
/// * Accounts: a ListenBrainz user token, a Last.fm session key (the
///   password only goes to Last.fm, once, and is not kept) and the user's
///   own Last.fm API key and secret (« Chacun entre ses clés »; keys given
///   at build time are only a default). All kept in [ScrobbleStore] (the
///   `userNoBackup` box): never in backups, never in the logs.
/// * Listens wait in a [ScrobbleQueue] that survives restarts (1,000 at
///   most) and are sent oldest first, in batches, with a growing wait after
///   each failure. Nothing here ever waits on playback, nor makes it wait.
/// * "Now playing" is sent once, not retried (both services ask that).
/// * Paused: nothing is recorded nor sent.
class OndeaScrobbler {
  OndeaScrobbler({
    ScrobbleStore? store,
    ListenBrainzClient? listenBrainz,
    LastFmKeys lastFmKeys = LastFmKeys.fromEnvironment,
    this._lastFmHttp,
    DateTime Function()? clock,
    Future<void> Function(Duration)? wait,
  }) : _store = store ?? const HiveScrobbleStore(),
       _listenBrainz = listenBrainz ?? ListenBrainzClient(),
       _buildLastFmKeys = lastFmKeys.isSet ? lastFmKeys : null,
       _clock = clock ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed {
    queue = ScrobbleQueue(_store);
  }

  static OndeaScrobbler? _instance;

  /// The app's scrobbler.
  static OndeaScrobbler get instance => _instance ??= OndeaScrobbler();

  @visibleForTesting
  static set instance(OndeaScrobbler value) => _instance = value;

  static const accountsKey = 'ondeaScrobbleAccounts';
  static const pausedKey = 'ondeaScrobblePaused';

  final ScrobbleStore _store;
  final ListenBrainzClient _listenBrainz;
  final LastFmKeys? _buildLastFmKeys;
  http.Client? _lastFmHttp;
  LastFmClient? _lastFmClient;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _wait;
  late final ScrobbleQueue queue;

  /// The ListenBrainz and Last.fm user names, when connected.
  final listenBrainzUser = ValueNotifier<String?>(null);
  final lastFmUser = ValueNotifier<String?>(null);

  /// Services whose token or session was refused: connect again.
  final expired = ValueNotifier<Set<ScrobbleService>>(const {});

  /// The Last.fm API key and secret the user entered, or null.
  final lastFmOwnKeys = ValueNotifier<LastFmKeys?>(null);

  /// Listens waiting to be sent.
  final pending = ValueNotifier<int>(0);

  /// Scrobbling paused by the user.
  final paused = ValueNotifier<bool>(false);

  /// Everything the page shows.
  late final Listenable changes = Listenable.merge([
    listenBrainzUser,
    lastFmUser,
    lastFmOwnKeys,
    expired,
    pending,
    paused,
  ]);

  String? _listenBrainzToken;
  String? _lastFmKey;
  bool _loaded = false;

  /// The Last.fm keys calls are signed with: the user's, else the build's.
  LastFmKeys? get lastFmKeys => lastFmOwnKeys.value ?? _buildLastFmKeys;

  /// Last.fm can be signed in to: API keys are known.
  bool get lastFmAvailable => lastFmKeys != null;

  /// A Last.fm client for the current keys (a new one when they change).
  LastFmClient? get _lastFm {
    final keys = lastFmKeys;
    if (keys == null) return null;
    final client = _lastFmClient;
    if (client != null && client.keys == keys) return client;
    return _lastFmClient = LastFmClient(
      keys: keys,
      client: _lastFmHttp ??= http.Client(),
    );
  }

  bool isConnected(ScrobbleService service) => switch (service) {
    ScrobbleService.listenBrainz => _listenBrainzToken != null,
    ScrobbleService.lastFm => lastFmKeys != null && _lastFmKey != null,
  };

  Set<ScrobbleService> get connected => {
    for (final s in ScrobbleService.values)
      if (isConnected(s)) s,
  };

  /// Something to send to: connected and not paused.
  bool get active => !paused.value && connected.isNotEmpty;

  // ------------------------------------------------------------- state

  /// Reads the accounts and waiting listens (once), then sends them.
  void start() {
    load();
    unawaited(flush());
  }

  /// Reads the saved accounts, pause and waiting listens.
  void load() {
    if (_loaded) return;
    _loaded = true;
    final raw = _store.read(accountsKey);
    final accounts = raw is Map ? raw : const {};
    final lbToken = accounts['lbToken'];
    final lbUser = accounts['lbUser'];
    if (lbToken is String && cleanListenBrainzToken(lbToken) != null) {
      _listenBrainzToken = lbToken;
      listenBrainzUser.value = lbUser is String ? lbUser : '';
    }
    final apiKey = accounts['lfmApiKey'];
    final secret = accounts['lfmSecret'];
    if (apiKey is String && secret is String) {
      lastFmOwnKeys.value = LastFmKeys.parse(apiKey, secret);
    }
    final lfmKey = accounts['lfmKey'];
    final lfmUser = accounts['lfmUser'];
    if (lfmKey is String && lfmKey.isNotEmpty) {
      _lastFmKey = lfmKey;
      lastFmUser.value = lfmUser is String ? lfmUser : '';
    }
    final gone = accounts['expired'];
    expired.value = {
      if (gone is List)
        for (final code in gone) ?ScrobbleService.fromCode(code),
    };
    paused.value = _store.read(pausedKey) == true;
    queue.load();
    if (lastFmKeys == null && queue.countFor(ScrobbleService.lastFm) > 0) {
      // No Last.fm keys any more: its listens can never leave.
      unawaited(queue.dropService(ScrobbleService.lastFm));
    }
    _countPending();
  }

  Future<void> _saveAccounts() => _store.write(accountsKey, {
    if (_listenBrainzToken != null) ...{
      'lbToken': _listenBrainzToken,
      'lbUser': listenBrainzUser.value ?? '',
    },
    if (_lastFmKey != null) ...{
      'lfmKey': _lastFmKey,
      'lfmUser': lastFmUser.value ?? '',
    },
    if (lastFmOwnKeys.value case final keys?) ...{
      'lfmApiKey': keys.apiKey,
      'lfmSecret': keys.secret,
    },
    'expired': [for (final s in expired.value) s.code],
  });

  void _countPending() => pending.value = queue.length;

  Future<void> setPaused(bool value) async {
    load();
    paused.value = value;
    await _store.write(pausedKey, value ? true : null);
    if (!value) unawaited(flush());
  }

  void _setExpired(ScrobbleService service, bool value) {
    final next = {...expired.value};
    if (value ? next.add(service) : next.remove(service)) {
      expired.value = next;
      unawaited(_saveAccounts());
    }
  }

  // ---------------------------------------------------------- accounts

  /// Checks [token] with ListenBrainz and keeps it. Returns the user name.
  /// Throws a [ScrobbleException] (`auth`: not a valid token).
  Future<String> connectListenBrainz(String token) async {
    load();
    final clean = cleanListenBrainzToken(token);
    if (clean == null) throw const ScrobbleException(ScrobbleFailure.auth);
    final name = await _listenBrainz.validateToken(clean);
    _listenBrainzToken = clean;
    listenBrainzUser.value = name;
    _retryAt.remove(ScrobbleService.listenBrainz);
    _failures.remove(ScrobbleService.listenBrainz);
    _setExpired(ScrobbleService.listenBrainz, false);
    await _saveAccounts();
    logger.log('Scrobbling: ListenBrainz connected');
    unawaited(flush());
    return name;
  }

  /// Signs in to Last.fm and keeps the session key only. Returns the user
  /// name. Throws a [ScrobbleException] (`auth`: wrong name or password).
  Future<String> connectLastFm(String username, String password) async {
    load();
    final client = _lastFm;
    if (client == null) {
      throw const ScrobbleException(ScrobbleFailure.rejected, 'no API key');
    }
    if (username.trim().isEmpty || password.isEmpty) {
      throw const ScrobbleException(ScrobbleFailure.auth);
    }
    final session = await client.getMobileSession(username, password);
    _lastFmKey = session.key;
    lastFmUser.value = session.name;
    _retryAt.remove(ScrobbleService.lastFm);
    _failures.remove(ScrobbleService.lastFm);
    _setExpired(ScrobbleService.lastFm, false);
    await _saveAccounts();
    logger.log('Scrobbling: Last.fm connected');
    unawaited(flush());
    return session.name;
  }

  /// Checks the user's Last.fm [apiKey] and [secret] with one signed call,
  /// without keeping them. Throws a [ScrobbleException]
  /// ([ScrobbleFailure.keys]: badly shaped, or refused by Last.fm).
  Future<LastFmKeys> checkLastFmKeys(String apiKey, String secret) async {
    final keys = LastFmKeys.parse(apiKey, secret);
    if (keys == null) {
      throw const ScrobbleException(ScrobbleFailure.keys, 'format');
    }
    await LastFmClient(
      keys: keys,
      client: _lastFmHttp ??= http.Client(),
    ).checkKeys();
    return keys;
  }

  /// Checks, then keeps the user's own Last.fm keys. A session made with
  /// other keys cannot be used with these: sign in again (the listens
  /// waiting are kept).
  Future<void> saveLastFmKeys(String apiKey, String secret) async {
    load();
    final keys = await checkLastFmKeys(apiKey, secret);
    if (keys != lastFmKeys) {
      _lastFmKey = null;
      lastFmUser.value = null;
    }
    lastFmOwnKeys.value = keys;
    _retryAt.remove(ScrobbleService.lastFm);
    _failures.remove(ScrobbleService.lastFm);
    _setExpired(ScrobbleService.lastFm, false);
    await _saveAccounts();
    logger.log('Scrobbling: Last.fm keys saved');
  }

  /// Forgets the user's own Last.fm keys, the session made with them and
  /// the listens waiting for Last.fm.
  Future<void> removeLastFmKeys() async {
    load();
    lastFmOwnKeys.value = null;
    await disconnect(ScrobbleService.lastFm);
    logger.log('Scrobbling: Last.fm keys removed');
  }

  /// Forgets the account of [service] and the listens waiting for it.
  Future<void> disconnect(ScrobbleService service) async {
    load();
    switch (service) {
      case ScrobbleService.listenBrainz:
        _listenBrainzToken = null;
        listenBrainzUser.value = null;
      case ScrobbleService.lastFm:
        _lastFmKey = null;
        lastFmUser.value = null;
    }
    _retryAt.remove(service);
    _failures.remove(service);
    _timers.remove(service)?.cancel();
    final next = {...expired.value}..remove(service);
    expired.value = next;
    await _saveAccounts();
    await queue.dropService(service);
    _countPending();
  }

  // ------------------------------------------------------------ events

  /// [track] started playing.
  void nowPlaying(ScrobbleTrack track) {
    if (!active) return;
    final now = _clock();
    for (final service in connected) {
      if (expired.value.contains(service)) continue;
      final retryAt = _retryAt[service];
      if (retryAt != null && now.isBefore(retryAt)) continue;
      unawaited(_nowPlaying(service, track));
    }
  }

  Future<void> _nowPlaying(ScrobbleService service, ScrobbleTrack track) async {
    try {
      switch (service) {
        case ScrobbleService.listenBrainz:
          await _listenBrainz.submit(_listenBrainzToken!, [
            track,
          ], playingNow: true);
          _noteRateLimit();
        case ScrobbleService.lastFm:
          await _lastFm!.updateNowPlaying(_lastFmKey!, track);
      }
    } on ScrobbleException catch (e) {
      if (e.failure == ScrobbleFailure.auth ||
          e.failure == ScrobbleFailure.keys) {
        _setExpired(service, true);
      }
    } catch (_) {
      // Never let "now playing" bother playback.
    }
  }

  /// [track] counts as a listen: it waits in the queue, then goes.
  Future<void> scrobble(ScrobbleTrack track) async {
    if (!active) return;
    try {
      await queue.add(track, connected);
    } catch (e) {
      logger.log('Scrobbling: could not save a listen', error: e);
    }
    _countPending();
    unawaited(flush());
  }

  // ----------------------------------------------------------- sending

  final Map<ScrobbleService, int> _failures = {};
  final Map<ScrobbleService, DateTime> _retryAt = {};
  final Map<ScrobbleService, Timer> _timers = {};
  Future<void>? _flushing;
  bool _flushAgain = false;

  /// When [service] is tried again after a failure, if it waits.
  @visibleForTesting
  DateTime? retryAt(ScrobbleService service) => _retryAt[service];

  /// Sends the waiting listens to every service that can take them now.
  /// Called while a send runs, it runs once more after it, and waits for
  /// that too.
  Future<void> flush() {
    final running = _flushing;
    if (running != null) {
      _flushAgain = true;
      return running;
    }
    return _flushing = _flushLoop().whenComplete(() => _flushing = null);
  }

  Future<void> _flushLoop() async {
    do {
      _flushAgain = false;
      await _flushAll();
    } while (_flushAgain);
  }

  Future<void> _flushAll() async {
    load();
    if (paused.value) return;
    for (final service in ScrobbleService.values) {
      try {
        await _flushService(service);
      } catch (e) {
        logger.log('Scrobbling: ${service.name} send failed', error: e);
      }
    }
    _countPending();
  }

  bool _canSend(ScrobbleService service) {
    if (!isConnected(service) || expired.value.contains(service)) {
      return false;
    }
    final retryAt = _retryAt[service];
    return retryAt == null || !_clock().isBefore(retryAt);
  }

  Future<void> _flushService(ScrobbleService service) async {
    var first = true;
    var limit = service == ScrobbleService.listenBrainz
        ? listenBrainzBatch
        : lastFmBatch;
    while (_canSend(service) && !paused.value) {
      final batch = queue.waitingFor(service, limit);
      if (batch.isEmpty) return;
      // ListenBrainz: never more than one call a second.
      if (!first && service == ScrobbleService.listenBrainz) {
        await _wait(const Duration(seconds: 1));
      }
      first = false;
      try {
        await _send(service, [for (final item in batch) item.track]);
        _failures.remove(service);
        _retryAt.remove(service);
        await queue.done(service, batch);
      } on ScrobbleException catch (e) {
        switch (e.failure) {
          case ScrobbleFailure.retry:
            _backOff(service, e.retryAfter);
            logger.log('Scrobbling: ${service.name} will retry ($e)');
            return;
          case ScrobbleFailure.auth || ScrobbleFailure.keys:
            _setExpired(service, true);
            logger.log('Scrobbling: ${service.name} needs a new sign-in');
            return;
          case ScrobbleFailure.rejected when batch.length > 1:
            // One bad listen must not take the others with it: one by one.
            limit = 1;
            continue;
          case ScrobbleFailure.rejected:
            // Sending it again would be refused again.
            logger.log(
              'Scrobbling: ${service.name} refused ${batch.length} ($e)',
            );
            await queue.done(service, batch);
        }
      }
      _countPending();
    }
  }

  Future<void> _send(ScrobbleService service, List<ScrobbleTrack> tracks) {
    switch (service) {
      case ScrobbleService.listenBrainz:
        return _listenBrainz
            .submit(_listenBrainzToken!, tracks)
            .then((_) => _noteRateLimit());
      case ScrobbleService.lastFm:
        // Accepted or ignored (filtered, too old): either way it is done.
        return _lastFm!.scrobble(_lastFmKey!, tracks);
    }
  }

  /// Waits for ListenBrainz's window when no request is left in it.
  void _noteRateLimit() {
    final limit = _listenBrainz.lastRateLimit;
    if (limit == null || limit.remaining > 0) return;
    _schedule(ScrobbleService.listenBrainz, limit.resetIn);
  }

  void _backOff(ScrobbleService service, Duration? asked) {
    final failures = (_failures[service] ?? 0) + 1;
    _failures[service] = failures;
    final grown =
        scrobbleFirstBackoff * math.pow(2, math.min(failures - 1, 10)).toInt();
    var delay = grown > scrobbleMaxBackoff ? scrobbleMaxBackoff : grown;
    if (asked != null && asked > delay) delay = asked;
    _schedule(service, delay);
  }

  void _schedule(ScrobbleService service, Duration delay) {
    _retryAt[service] = _clock().add(delay);
    _timers.remove(service)?.cancel();
    _timers[service] = Timer(delay, () {
      _timers.remove(service);
      unawaited(flush());
    });
  }

  /// Stops the retry timers (tests).
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
  }
}
