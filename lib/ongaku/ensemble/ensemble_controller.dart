/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Ensemble »: the one session this phone is in, as host or
/// guest, and what ties it to Musify's player. Nothing runs (no server, no
/// socket, no timer) unless a session was started from the Ensemble page
/// or a join link; everything stops with it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_multicast_lock/flutter_multicast_lock.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/ensemble/clock_sync.dart';
import 'package:musify/ongaku/ensemble/collab_store.dart';
import 'package:musify/ongaku/ensemble/ensemble_discovery.dart';
import 'package:musify/ongaku/ensemble/ensemble_guest.dart';
import 'package:musify/ongaku/ensemble/ensemble_host.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/ensemble_player.dart';
import 'package:musify/ongaku/ensemble/ensemble_settings.dart';
import 'package:musify/ongaku/ensemble/guest_sync.dart';
import 'package:musify/ongaku/ensemble/party_queue.dart';
import 'package:musify/ongaku/ensemble/party_server.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';
import 'package:musify/ongaku/filtres/filtres_hooks.dart' show ondeaSkipInQueue;
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/services/common_services.dart' show fetchSongsList;
import 'package:musify/services/local_sync_service.dart';

enum EnsembleRole { none, host, guest }

/// Why a session could not start.
enum EnsembleStartError { noWifi, failed }

/// The application id, for the web page's « Ouvrir dans Breeze ».
const ensembleAppPackage = 'dev.orikami.breeze';

class BreezeEnsemble {
  BreezeEnsemble._();

  static final instance = BreezeEnsemble._();

  /// The player the sessions drive (a fake one in tests).
  EnsemblePlayer player = MusifyEnsemblePlayer();

  /// This phone's Wi-Fi address (a fixed one in tests).
  Future<String?> Function() addressLookup = ensembleLocalAddress;

  final role = ValueNotifier<EnsembleRole>(EnsembleRole.none);

  /// How the last guest session ended, until a new one starts.
  final lastEnding = ValueNotifier<GuestEnding?>(null);

  EnsembleHostSession? get hostSession => _host;
  EnsembleGuestSession? get guestSession => _guest;

  EnsembleHostSession? _host;
  EnsembleGuestSession? _guest;

  bool get active => role.value != EnsembleRole.none;

  Future<EnsembleStartError?> startHosting() async {
    if (_host != null) return null;
    await leave();
    final address = await addressLookup();
    if (address == null) return EnsembleStartError.noWifi;
    final session = EnsembleHostSession._(player, address);
    try {
      await session._start();
    } catch (e) {
      logger.log('Ensemble: could not start hosting: $e');
      await session._stop();
      return EnsembleStartError.failed;
    }
    _host = session;
    role.value = EnsembleRole.host;
    return null;
  }

  Future<void> stopHosting() async {
    final session = _host;
    _host = null;
    if (role.value == EnsembleRole.host) role.value = EnsembleRole.none;
    await session?._stop();
  }

  Future<void> join(EnsembleJoinTarget target) async {
    await stopHosting();
    await _guest?._end(restore: false);
    lastEnding.value = null;
    late final EnsembleGuestSession session;
    session = EnsembleGuestSession._(player, target, () {
      if (_guest == session) {
        _guest = null;
        lastEnding.value = session.state.value.ending ?? GuestEnding.left;
        role.value = EnsembleRole.none;
      }
    });
    _guest = session;
    role.value = EnsembleRole.guest;
    await session._start();
  }

  /// Leaves a guest session, or ends a hosted one.
  Future<void> leave() async {
    await stopHosting();
    final guest = _guest;
    if (guest != null) await guest.leave();
  }
}

// ----------------------------------------------------------------- host

class EnsembleHostSession {
  EnsembleHostSession._(this._player, String address)
    : address = ValueNotifier(address);

  final EnsemblePlayer _player;
  final String sessionId = ensembleRandomToken();

  /// This phone's address on the Wi-Fi; the QR code follows it.
  final ValueNotifier<String> address;

  /// Party Mode: friends may add songs from the page.
  final partyOn = ValueNotifier<bool>(false);

  /// Changes when the QR code's address, token or key changes.
  final link = ValueNotifier<Uri?>(null);

  /// Counts the phones refused because their Breeze speaks another
  /// protocol (3.0), so the host can be told to update both.
  final otherVersion = ValueNotifier<int>(0);

  late final EnsembleHost host;
  late final PartyServer web;
  late final PartyQueue party;
  late final EnsembleResponder _responder;
  final _lock = FlutterMulticastLock();
  final List<Timer> _timers = [];
  StreamSubscription<void>? _changes;
  Timer? _soon;
  int _seq = 0;
  String? _lastSongId;

  Future<void> _start() async {
    party = PartyQueue(perGuestLimit: EnsembleSettings.partyLimit.value)
      ..onAdded = _onPartyAdd
      ..onRemoved = (item) => unawaited(_player.removeUpcoming(item.song.id));
    host =
        EnsembleHost(
            hostName: EnsembleSettings.displayName(),
            sessionId: sessionId,
            guestControl: EnsembleSettings.guestControl.value,
          )
          ..onCommand = _onCommand
          ..onKeyExposed = _updateLink
          ..onVersionMismatch = ((_) => otherVersion.value++)
          ..collabLists = CollabStore.summaries
          ..onCollabAdd = (add, guest) => CollabStore.add(add.listId, add.song);
    web = PartyServer(
      queue: party,
      search: _search,
      nowPlaying: () => (
        song: _songOf(_player.currentSong),
        next: [for (final s in _player.upcoming.take(10)) ?_songOf(s)],
      ),
      hostName: EnsembleSettings.displayName,
      // Breeze 3.1: without the key. The page is plain HTTP; the key stays
      // in the QR code (after `#`) and the page's script adds it.
      appLink: () => EnsembleJoinTarget(
        host: address.value,
        port: host.port!,
        name: EnsembleSettings.displayName(),
      ).toIntentLink(ensembleAppPackage),
      partyOpen: () => partyOn.value,
    );
    _responder = EnsembleResponder(
      answer: () => ensembleDiscoveryAnswer(
        name: EnsembleSettings.displayName(),
        port: host.port ?? 0,
        sessionId: sessionId,
        guests: host.guests.value.length,
      ),
    );
    await host.start();
    await web.start();
    await _acquireLock();
    await _responder.start();
    _updateLink();
    EnsembleSettings.guestControl.addListener(_onControl);
    EnsembleSettings.partyLimit.addListener(_onLimit);
    CollabStore.ids.addListener(host.broadcastCollab);
    _changes = _player.changes.listen((_) => _broadcastSoon());
    _timers
      ..add(Timer.periodic(const Duration(seconds: 3), (_) => _broadcast()))
      ..add(Timer.periodic(const Duration(seconds: 10), (_) => _checkAddress()))
      ..add(Timer.periodic(const Duration(seconds: 30), (_) => _keepLock()));
    _broadcast();
    logger.log('Ensemble: hosting');
  }

  Future<void> _stop() async {
    for (final timer in _timers) {
      timer.cancel();
    }
    _soon?.cancel();
    await _changes?.cancel();
    EnsembleSettings.guestControl.removeListener(_onControl);
    EnsembleSettings.partyLimit.removeListener(_onLimit);
    try {
      CollabStore.ids.removeListener(host.broadcastCollab);
      _responder.stop();
      await host.stop();
      await web.stop();
    } catch (_) {}
    await _releaseLock();
    logger.log('Ensemble: hosting ended');
  }

  void _onControl() => host.guestControl = EnsembleSettings.guestControl.value;

  void _onLimit() => party.setLimit(EnsembleSettings.partyLimit.value);

  void setParty(bool on) => partyOn.value = on;

  /// A new QR code: the old one (and its key) stop working.
  void renewCode() {
    host.renewKey();
    web.renewToken();
    _updateLink();
  }

  void _updateLink() {
    final port = web.port;
    link.value = port == null
        ? null
        : ensemblePartyUrl(address.value, port, web.token, key: host.key);
  }

  Future<void> _checkAddress() async {
    final now = await BreezeEnsemble.instance.addressLookup();
    if (now != null && now != address.value) {
      address.value = now;
      _updateLink();
    }
  }

  static EnsembleSong? _songOf(Map? song) =>
      song == null ? null : EnsembleSong.fromSongMap(song);

  void _broadcastSoon() {
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 60), _broadcast);
  }

  void _broadcast() {
    final song = _songOf(_player.currentSong);
    if (song?.id != _lastSongId) {
      _lastSongId = song?.id;
      party.nowPlaying(song?.id);
    }
    host.broadcast(
      StateMessage(
        seq: ++_seq,
        song: song,
        // While the host buffers, guests wait too.
        playing: _player.playing && _player.ready,
        positionMs: _player.position.inMilliseconds,
        atUs: EnsembleClock.nowUs(),
        rate: _player.speed.clamp(0.5, 2.0),
        next: [
          for (final s in _player.upcoming.take(maxEnsembleNextSongs))
            ?_songOf(s),
        ],
      ),
    );
  }

  void _onCommand(CommandMessage command, EnsembleGuestInfo guest) {
    unawaited(switch (command.command) {
      EnsembleCommand.play => _player.play(),
      EnsembleCommand.pause => _player.pause(),
      EnsembleCommand.next => _player.next(),
      EnsembleCommand.previous => _player.previous(),
      EnsembleCommand.seek => _player.seek(
        Duration(milliseconds: command.positionMs ?? 0),
      ),
    });
  }

  void _onPartyAdd(PartyItem item) {
    final waiting = {
      for (final i in party.waiting)
        if (i.id != item.id) i.song.id,
    };
    unawaited(
      _player
          .insertAfter({
            ...item.song.toSongMap(),
            'isManuallyAdded': true,
          }, waiting)
          .then((_) => _broadcastSoon()),
    );
  }

  Future<List<EnsembleSong>> _search(String query) async {
    final found = await fetchSongsList(query);
    return [
      for (final raw in found)
        if (raw is Map &&
            raw['isLive'] != true &&
            !ondeaSkipInQueue(raw) &&
            (raw['duration'] is! int || (raw['duration'] as int) <= 1200))
          ?EnsembleSong.fromSongMap(raw),
    ];
  }

  Future<void> _acquireLock() async {
    if (!_isAndroid) return;
    try {
      await _lock.acquireMulticastLock();
    } catch (e) {
      logger.log('Ensemble: no multicast lock: $e');
    }
  }

  Future<void> _keepLock() async {
    if (!_isAndroid) return;
    try {
      // Local sync shares the plugin's single lock and may have let it go.
      if (!await _lock.isMulticastLockHeld()) await _acquireLock();
    } catch (_) {}
  }

  Future<void> _releaseLock() async {
    if (!_isAndroid) return;
    // Local sync's server needs it too while it runs.
    if (LocalSyncService.instance.serverRunning.value) return;
    try {
      await _lock.releaseMulticastLock();
    } catch (_) {}
  }
}

bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

// ---------------------------------------------------------------- guest

class EnsembleGuestSession {
  EnsembleGuestSession._(this._player, EnsembleJoinTarget target, this._onEnd)
    : client = EnsembleGuestClient(
        target: target,
        name: EnsembleSettings.displayName(),
        device: EnsembleSettings.deviceId(),
        findAgain: _findAgain,
      );

  final EnsemblePlayer _player;
  final VoidCallback _onEnd;
  final EnsembleGuestClient client;
  late final GuestSync sync = GuestSync(
    player: _player,
    clock: client.clock,
    latencyMs: EnsembleSettings.latencyMs.value,
  );
  EnsembleQueueSnapshot? _snapshot;
  Timer? _ticker;
  bool _ended = false;

  ValueListenable<GuestState> get state => client.state;

  Future<void> _start() async {
    _snapshot = _player.snapshot();
    OndeaGuestMode.borrowed.value = true;
    client.state.addListener(_onState);
    client.hostState.addListener(_onHostState);
    client.control.addListener(_onControl);
    EnsembleSettings.latencyMs.addListener(_onLatency);
    sync.forward = client.command;
    await client.join();
  }

  static Future<List<EnsembleJoinTarget>> _findAgain(String sessionId) async {
    final found = await findNearbySessions(
      duration: const Duration(milliseconds: 1500),
    );
    return [
      for (final s in found)
        if (s.sessionId == sessionId) s.target,
    ];
  }

  void _onControl() => sync.control = client.control.value;

  void _onLatency() => sync.latencyMs = EnsembleSettings.latencyMs.value;

  void _onHostState() {
    final state = client.hostState.value;
    if (state != null) unawaited(sync.onState(state));
  }

  void _onState() {
    final state = client.state.value;
    if (state.phase == GuestPhase.live) {
      _ticker ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => unawaited(sync.tick()),
      );
      _onHostState();
    }
    if (state.phase == GuestPhase.ended) unawaited(_end());
  }

  Future<void> leave() async {
    await client.leave();
    await _end();
  }

  /// Stops following; the listener's own queue comes back, paused.
  Future<void> _end({bool restore = true}) async {
    if (_ended) return;
    _ended = true;
    _ticker?.cancel();
    client.hostState.removeListener(_onHostState);
    client.control.removeListener(_onControl);
    EnsembleSettings.latencyMs.removeListener(_onLatency);
    if (client.state.value.active) await client.leave();
    OndeaGuestMode.borrowed.value = false;
    final snapshot = _snapshot;
    try {
      await _player.setSpeed(snapshot?.speed ?? 1);
      if (restore && snapshot != null) {
        await _player.restore(snapshot);
      } else if (_player.playing) {
        await _player.pause();
      }
    } catch (e) {
      logger.log('Ensemble: could not put the queue back: $e');
    }
    _onEnd();
  }
}
