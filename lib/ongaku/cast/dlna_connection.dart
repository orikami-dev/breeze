/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0: one DLNA/UPnP renderer (a smart TV, a speaker) driven by
/// SOAP calls to its AVTransport and RenderingControl services, on the
/// home network. Renderers do not report the end of a song, so the phone
/// asks every second while casting (a few hundred bytes each time).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:musify/ongaku/cast/cast_models.dart';
import 'package:musify/ongaku/cast/dlna_protocol.dart';

class DlnaConnection implements CastConnection {
  DlnaConnection(
    this.device, {
    http.Client? client,
    this.pollEvery = const Duration(seconds: 1),
    this.maxFailures = 5,
  }) : _client = client ?? http.Client(),
       assert(device.dlna != null);

  @override
  final CastDevice device;
  final http.Client _client;
  final Duration pollEvery;
  final int maxFailures;

  final _statuses = StreamController<CastStatus>.broadcast();
  final _lost = LostSignal();
  Timer? _poll;
  bool _polling = false;
  int _failures = 0;
  int _tick = 0;
  bool _closed = false;

  /// The song was seen playing since it was loaded (a STOPPED after that,
  /// not asked by us, is its end).
  bool _sawPlaying = false;
  bool _ended = false;
  bool _commanded = false;
  Duration? _pendingSeek;
  Duration? _duration;
  double? _volume;
  CastStatus _last = const CastStatus(state: CastPlayerState.idle);

  DlnaEndpoints get _endpoints => device.dlna!;

  @override
  Stream<CastStatus> get statuses => _statuses.stream;

  @override
  Future<void> get lost => _lost.future;

  @override
  bool get canSetVolume => _endpoints.renderingControl != null;

  Future<SoapAnswer> _call(
    String action, [
    Map<String, String> arguments = const {},
    bool volume = false,
  ]) async {
    final service = volume ? renderingControlType : avTransportType;
    final url = volume ? _endpoints.renderingControl! : _endpoints.avTransport;
    final call = buildSoapCall(service, action, {
      'InstanceID': '0',
      ...arguments,
    });
    // Breeze 3.0.3: the renderer is a device of the network, not a friend:
    // its answer is read up to [maxSoapBytes] and no further (it was read
    // whole before being measured), and a redirect is not followed (the
    // control address was checked to be the device's own).
    final request = http.Request('POST', url)
      ..followRedirects = false
      ..headers['Content-Type'] = 'text/xml; charset="utf-8"'
      ..headers['SOAPACTION'] = call.soapAction
      ..headers['User-Agent'] = 'Breeze/3.0 UPnP/1.0 DLNADOC/1.50'
      ..bodyBytes = utf8.encode(call.body);
    final response = await _post(request).timeout(const Duration(seconds: 6));
    final answer = parseSoapAnswer(
      utf8.decode(response.bytes, allowMalformed: true),
    );
    if (answer == null) throw const FormatException('not SOAP');
    final fault = answer.fault;
    if (fault != null) throw fault;
    if (response.statusCode != 200) {
      throw FormatException('HTTP ${response.statusCode}');
    }
    return answer;
  }

  Future<({int statusCode, Uint8List bytes})> _post(
    http.Request request,
  ) async {
    final response = await _client.send(request);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > maxSoapBytes) {
        throw const FormatException('answer too big');
      }
      bytes.add(chunk);
    }
    return (statusCode: response.statusCode, bytes: bytes.takeBytes());
  }

  @override
  Future<void> connect() async {
    final answer = await _call('GetTransportInfo');
    final state = dlnaTransportState(answer.values['CurrentTransportState']);
    if (state == null) throw const FormatException('no transport state');
    if (canSetVolume) await _readVolume();
    _poll = Timer.periodic(pollEvery, (_) => unawaited(_pollOnce()));
  }

  Future<void> _readVolume() async {
    try {
      final answer = await _call('GetVolume', {'Channel': 'Master'}, true);
      final value = int.tryParse(answer.values['CurrentVolume'] ?? '');
      if (value != null && value >= 0 && value <= 100) _volume = value / 100;
    } catch (_) {
      // Some renderers have the service and refuse it: volume stays unknown.
    }
  }

  Future<void> _pollOnce() async {
    if (_polling || _closed) return;
    _polling = true;
    try {
      final info = await _call('GetTransportInfo');
      final position = await _call('GetPositionInfo');
      if (++_tick % 5 == 0 && canSetVolume) await _readVolume();
      _failures = 0;
      _onState(
        dlnaTransportState(info.values['CurrentTransportState']),
        parseUpnpTime(position.values['RelTime']),
        parseUpnpTime(position.values['TrackDuration']),
      );
    } catch (_) {
      if (++_failures >= maxFailures) _goneAway();
    } finally {
      _polling = false;
    }
  }

  void _onState(CastPlayerState? state, Duration? position, Duration? total) {
    if (state == null || _commanded) return;
    if (total != null && total > Duration.zero) _duration = total;
    var effective = state;
    if (state == CastPlayerState.playing) {
      _sawPlaying = true;
      final seekTo = _pendingSeek;
      if (seekTo != null) {
        _pendingSeek = null;
        unawaited(seek(seekTo));
      }
    }
    if (state == CastPlayerState.idle && _sawPlaying) {
      if (_ended) return;
      _ended = true;
      effective = CastPlayerState.finished;
    }
    _emit(
      CastStatus(
        state: effective,
        position: position ?? _last.position,
        duration: _duration,
        volume: _volume,
      ),
    );
  }

  void _emit(CastStatus status) {
    _last = status;
    if (!_statuses.isClosed) _statuses.add(status);
  }

  /// Runs [action] as ours: the poller ignores what it sees meanwhile, so
  /// a STOPPED we caused is not taken for the end of the song.
  Future<void> _ours(Future<void> Function() action) async {
    _commanded = true;
    try {
      await action();
    } finally {
      _commanded = false;
    }
  }

  @override
  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoplay = true,
  }) => _ours(() async {
    _sawPlaying = false;
    _ended = false;
    _duration = media.duration;
    _emit(
      CastStatus(
        state: CastPlayerState.loading,
        duration: _duration,
        volume: _volume,
      ),
    );
    try {
      await _call('Stop');
    } catch (_) {
      // Nothing was loaded: fine.
    }
    await _call('SetAVTransportURI', {
      'CurrentURI': media.url,
      'CurrentURIMetaData': buildDidlLite(media),
    });
    _pendingSeek = startAt > const Duration(seconds: 1) ? startAt : null;
    if (autoplay) {
      await _call('Play', {'Speed': '1'});
    } else {
      _emit(_last.copyWith(state: CastPlayerState.paused, position: startAt));
    }
  });

  @override
  Future<void> play() => _ours(() async {
    await _call('Play', {'Speed': '1'});
    _emit(_last.copyWith(state: CastPlayerState.playing));
  });

  @override
  Future<void> pause() => _ours(() async {
    await _call('Pause');
    _emit(_last.copyWith(state: CastPlayerState.paused));
  });

  @override
  Future<void> seek(Duration position) => _ours(() async {
    if (!_sawPlaying && _last.state != CastPlayerState.paused) {
      _pendingSeek = position;
      return;
    }
    await _call('Seek', {'Unit': 'REL_TIME', 'Target': upnpTime(position)});
    _emit(_last.copyWith(position: position));
  });

  @override
  Future<void> setVolume(double level) async {
    if (!canSetVolume) return;
    final value = (level.clamp(0.0, 1.0) * 100).round();
    _volume = value / 100;
    _emit(_last.copyWith(volume: _volume));
    try {
      await _call('SetVolume', {
        'Channel': 'Master',
        'DesiredVolume': '$value',
      }, true);
    } catch (_) {}
  }

  void _goneAway() {
    if (_lost.fired) return;
    _lost.fire();
    unawaited(_shutdown());
  }

  @override
  Future<void> close({bool stopReceiver = true}) async {
    if (_closed) return;
    _poll?.cancel();
    if (stopReceiver) {
      try {
        await _call('Stop');
      } catch (_) {}
    }
    _lost.fire();
    await _shutdown();
  }

  Future<void> _shutdown() async {
    if (_closed) return;
    _closed = true;
    _poll?.cancel();
    _client.close();
    await _statuses.close();
  }
}
