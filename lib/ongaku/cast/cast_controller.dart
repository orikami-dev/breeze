/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Diffuser »: playing on a TV or a speaker.
///
/// The queue stays on the phone: the player resolves each song as usual,
/// then hands it here instead of to its own audio player, and the phone
/// sends it to the receiver. The phone becomes the remote (play, pause,
/// seek, next, volume keys); at the end of a song it loads the next one.
/// When the receiver is lost, the music comes back to the phone, paused.
///
/// States: off, connecting (to a device), on (a device plays). Everything
/// about the player goes through [CastHost], so tests drive it with a
/// fake.
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/cast/cast_media.dart';
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/cast_proxy.dart';
import 'package:musify/ongaku/cast/chromecast_connection.dart';
import 'package:musify/ongaku/cast/dlna_connection.dart';
import 'package:rxdart/rxdart.dart';

enum CastNotice { connectFailed, lost, cantPlay }

/// What the controller needs of the player.
abstract class CastHost {
  Duration get localPosition;
  bool get localPlaying;

  /// Pauses the phone's own player (not the cast).
  Future<void> pauseLocal();

  /// Plays the current song again through the player, which hands it to
  /// [BreezeCast.loadSong].
  Future<void> loadCurrent({required bool play});

  /// Back on the phone at [position].
  Future<void> resumeLocal(Duration position, {required bool play});

  /// The receiver's state changed: publish it (notification, mini player).
  void refreshState();

  /// The song ended on the receiver: next one (repeat, sleep timer...).
  Future<void> songEnded();

  /// The volume keys move the receiver's volume ([level] 0..1), or the
  /// phone's again (null).
  void setRemoteVolume(double? level);

  void notify(CastNotice notice, String deviceName);

  /// Keeps the phone awake while a device plays.
  Future<void> keepAwake({required bool on});

  /// The phone's address on the network of [deviceHost].
  Future<String?> localAddress(String deviceHost);
}

enum CastPhase { connecting, on }

class CastSession {
  const CastSession(this.device, this.phase);
  final CastDevice device;
  final CastPhase phase;
}

CastConnection defaultCastConnection(CastDevice device) =>
    device.kind == CastKind.chromecast
    ? ChromecastConnection(device)
    : DlnaConnection(device);

/// The phone's IPv4 addresses on the home network.
Future<String?> castLocalAddress(String deviceHost) async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return pickLocalAddress([
      for (final i in interfaces)
        for (final a in i.addresses)
          if (!a.isLoopback) a.address,
    ], deviceHost);
  } catch (_) {
    return null;
  }
}

class BreezeCast {
  BreezeCast({
    required this.host,
    required this.resolver,
    CastConnection Function(CastDevice device)? connect,
    CastProxy? proxy,
    this.connectTimeout = const Duration(seconds: 25),
  }) : _connect = connect ?? defaultCastConnection,
       proxy = proxy ?? CastProxy();

  /// Set once by the binding (and by tests).
  static BreezeCast? instance;

  /// True while songs go to a device (connecting included).
  static bool get active => instance?.session.value != null;

  final CastHost host;
  final CastMediaResolver resolver;
  final CastProxy proxy;
  final CastConnection Function(CastDevice device) _connect;
  final Duration connectTimeout;

  final session = ValueNotifier<CastSession?>(null);

  CastConnection? _connection;
  StreamSubscription<CastStatus>? _statuses;
  CastStatus _status = const CastStatus(state: CastPlayerState.idle);
  DateTime _statusAt = DateTime.now();
  bool _wantPlay = false;
  Duration? _pendingStart;
  int _loads = 0;
  int _failures = 0;
  bool _ending = false;
  bool _leaving = false;
  final _activeChanges = BehaviorSubject<bool>.seeded(false);

  CastStatus get status => _status;
  CastDevice? get device => session.value?.device;
  bool get isOn => session.value?.phase == CastPhase.on;

  /// Whether the receiver plays (or is about to).
  bool get playing =>
      _status.playing ||
      (_wantPlay &&
          (_status.state == CastPlayerState.loading ||
              _status.state == CastPlayerState.idle));

  /// The receiver's position now, counted on from its last report.
  Duration get position {
    var p = _status.position;
    if (_status.state == CastPlayerState.playing) {
      p += DateTime.now().difference(_statusAt);
    }
    final total = _status.duration;
    if (total != null && total > Duration.zero && p > total) p = total;
    return p;
  }

  double? get volume => _status.volume;

  void _setStatus(CastStatus status) {
    _status = status;
    _statusAt = DateTime.now();
  }

  void _setSession(CastSession? value) {
    session.value = value;
    _activeChanges.add(value != null);
  }

  // ------------------------------------------------------------ session

  /// Moves the music to [target]; the position is kept.
  Future<bool> start(CastDevice target) async {
    final current = session.value;
    if (current?.device == target) return true;
    final wasCasting = current != null;
    final at = wasCasting ? position : host.localPosition;
    final play = wasCasting ? playing : host.localPlaying;
    if (wasCasting) {
      await _teardown(stopReceiver: true);
    } else {
      await host.pauseLocal();
    }
    final connection = _connect(target);
    _connection = connection;
    _wantPlay = play;
    _setStatus(CastStatus(state: CastPlayerState.loading, position: at));
    _setSession(CastSession(target, CastPhase.connecting));
    host.refreshState();
    try {
      await connection.connect().timeout(connectTimeout);
      final address = await host.localAddress(target.host);
      if (address == null) throw const SocketException('no Wi-Fi address');
      await proxy.start(address);
    } catch (e) {
      debugPrint('Breeze cast: connection failed: $e');
      if (_connection != connection) return false; // another device chosen
      await _teardown(stopReceiver: false);
      host.notify(CastNotice.connectFailed, target.name);
      await host.resumeLocal(at, play: play);
      return false;
    }
    if (_connection != connection) return false;
    _statuses = connection.statuses.listen(_onStatus);
    unawaited(connection.lost.then((_) => _onLost(connection)));
    _failures = 0;
    _setSession(CastSession(target, CastPhase.on));
    await host.keepAwake(on: true);
    host.setRemoteVolume(_status.volume ?? 0.5);
    _pendingStart = at;
    await host.loadCurrent(play: play);
    return true;
  }

  /// Back to the phone (the user chose « Sur ce téléphone »): the music
  /// goes on there if it was playing.
  Future<void> stop() async {
    if (session.value == null) return;
    final at = position;
    final play = playing;
    await _teardown(stopReceiver: true);
    await host.resumeLocal(at, play: play);
  }

  Future<void> _onLost(CastConnection connection) async {
    if (_leaving || _connection != connection) return;
    final name = connection.device.name;
    final at = position;
    await _teardown(stopReceiver: false);
    host.notify(CastNotice.lost, name);
    await host.resumeLocal(at, play: false);
  }

  Future<void> _teardown({required bool stopReceiver}) async {
    final connection = _connection;
    _connection = null;
    _leaving = true;
    try {
      await _statuses?.cancel();
      _statuses = null;
      await connection?.close(stopReceiver: stopReceiver);
    } catch (_) {
    } finally {
      _leaving = false;
    }
    _loads++;
    _pendingStart = null;
    _setSession(null);
    await proxy.stop();
    await host.keepAwake(on: false);
    host
      ..setRemoteVolume(null)
      ..refreshState();
  }

  // ------------------------------------------------------------ songs

  /// The player's hook: [source] is the resolved file path or address.
  /// False when the receiver could not take it (the player then handles
  /// the error like any other: next song, toast).
  Future<bool> loadSong(
    CastSongInfo song,
    String source, {
    required bool isFile,
    required bool playWhenReady,
  }) async {
    final connection = _connection;
    final target = device;
    if (connection == null || target == null) return false;
    final token = ++_loads;
    final start = _pendingStart ?? Duration.zero;
    _pendingStart = null;
    _wantPlay = playWhenReady;
    _setStatus(
      CastStatus(
        state: CastPlayerState.loading,
        position: start,
        duration: song.duration,
        volume: _status.volume,
      ),
    );
    host.refreshState();
    try {
      final media = await resolver.resolve(
        song: song,
        source: source,
        isFile: isFile,
        device: target,
        proxy: proxy,
      );
      if (token != _loads) return false;
      await connection.load(media, startAt: start, autoplay: playWhenReady);
      if (token != _loads) return false;
      _failures = 0;
      return true;
    } catch (e) {
      debugPrint('Breeze cast: load failed: $e');
      if (token != _loads) return false;
      if (++_failures >= 3) {
        // Three songs in a row refused: back to the phone.
        unawaited(_giveUp());
      }
      return false;
    }
  }

  Future<void> _giveUp() async {
    final name = device?.name ?? '';
    final at = position;
    await _teardown(stopReceiver: true);
    host.notify(CastNotice.cantPlay, name);
    await host.resumeLocal(at, play: false);
  }

  void _onStatus(CastStatus incoming) {
    if (incoming.volume != null &&
        (incoming.volume! - (_status.volume ?? -1)).abs() > 0.004) {
      host.setRemoteVolume(incoming.volume);
    }
    final loading = _status.state == CastPlayerState.loading;
    switch (incoming.state) {
      case CastPlayerState.idle || CastPlayerState.loading when loading:
        // The receiver is between songs: keep showing the new one coming.
        _setStatus(_status.copyWith(volume: incoming.volume));
        return;
      case CastPlayerState.finished:
        if (_ending || loading) return;
        _setStatus(
          incoming.copyWith(position: incoming.duration ?? _status.duration),
        );
        host.refreshState();
        _ending = true;
        unawaited(host.songEnded().whenComplete(() => _ending = false));
        return;
      case CastPlayerState.failed:
        if (_ending) return;
        _setStatus(incoming);
        _ending = true;
        if (++_failures >= 3) {
          unawaited(_giveUp().whenComplete(() => _ending = false));
          return;
        }
        host.notify(CastNotice.cantPlay, device?.name ?? '');
        unawaited(host.songEnded().whenComplete(() => _ending = false));
        return;
      default:
        _setStatus(
          incoming.duration == null
              ? incoming.copyWith(duration: _status.duration)
              : incoming,
        );
        if (incoming.state == CastPlayerState.playing) _wantPlay = true;
        if (incoming.state == CastPlayerState.paused) _wantPlay = false;
        host.refreshState();
    }
  }

  // ------------------------------------------------------------ remote

  Future<void> play() async {
    final connection = _connection;
    _wantPlay = true;
    if (connection == null || !isOn) return;
    final state = _status.state;
    if (state == CastPlayerState.finished ||
        state == CastPlayerState.failed ||
        state == CastPlayerState.idle) {
      _pendingStart = state == CastPlayerState.idle ? position : null;
      await host.loadCurrent(play: true);
      return;
    }
    _setStatus(_status.copyWith(state: CastPlayerState.playing));
    host.refreshState();
    await connection.play();
  }

  Future<void> pause() async {
    final connection = _connection;
    _wantPlay = false;
    if (connection == null) return;
    _setStatus(
      _status.copyWith(state: CastPlayerState.paused, position: position),
    );
    host.refreshState();
    await connection.pause();
  }

  Future<void> seek(Duration to) async {
    final connection = _connection;
    if (connection == null) return;
    _setStatus(_status.copyWith(position: to));
    host.refreshState();
    await connection.seek(to);
  }

  /// « Répéter ce titre » and « précédent » within the first seconds.
  Future<void> restart() async {
    final state = _status.state;
    if (state == CastPlayerState.finished ||
        state == CastPlayerState.failed ||
        state == CastPlayerState.idle) {
      await host.loadCurrent(play: true);
    } else {
      await seek(Duration.zero);
      if (!_status.playing) await play();
    }
  }

  bool get canSetVolume => _connection?.canSetVolume ?? false;

  Future<void> setVolume(double level) async {
    final connection = _connection;
    if (connection == null || !connection.canSetVolume) return;
    final value = level.clamp(0.0, 1.0);
    _setStatus(_status.copyWith(volume: value));
    host.setRemoteVolume(value);
    await connection.setVolume(value);
  }

  /// A volume key: one step of [volumeSteps].
  Future<void> stepVolume(int direction) =>
      setVolume((volume ?? 0.5) + direction / volumeSteps);

  static const volumeSteps = 20;

  // ------------------------------------------------------------ for the player

  /// The player's state with the receiver's play/pause and position.
  PlaybackState adjust(
    PlaybackState state,
    List<MediaControl> Function(bool playing) controls,
  ) {
    final isPlaying = playing;
    final processing = switch (_status.state) {
      CastPlayerState.loading => AudioProcessingState.loading,
      CastPlayerState.buffering => AudioProcessingState.buffering,
      _ => AudioProcessingState.ready,
    };
    final at = position;
    return state.copyWith(
      controls: controls(isPlaying),
      playing: isPlaying,
      processingState: processing,
      updatePosition: at,
      bufferedPosition: at,
      speed: 1,
    );
  }

  PositionData get positionData =>
      PositionData(position, position, _status.duration ?? Duration.zero);

  /// The player's positions, or the receiver's while casting.
  Stream<PositionData> positions(Stream<PositionData> local) =>
      _activeChanges.distinct().switchMap(
        (on) => on
            ? Stream<PositionData>.periodic(
                const Duration(milliseconds: 500),
                (_) => positionData,
              ).startWith(positionData)
            : local,
      );
}
