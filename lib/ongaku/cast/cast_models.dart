/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Diffuser »: what the cast code passes around. A device
/// found on the local network (a Google Cast device or a DLNA/UPnP
/// renderer), what is sent to it, and what it says back.
library;

import 'dart:async';

enum CastKind { chromecast, dlna }

/// What the list shows as the device's icon.
enum CastDeviceType { tv, speaker, group }

/// The addresses of a DLNA renderer's two services.
class DlnaEndpoints {
  const DlnaEndpoints({required this.avTransport, this.renderingControl});

  /// AVTransport:1 control URL (load, play, pause, seek, position).
  final Uri avTransport;

  /// RenderingControl:1 control URL (volume), when the renderer has one.
  final Uri? renderingControl;
}

class CastDevice {
  CastDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.type,
    required this.host,
    required this.port,
    this.model,
    this.dlna,
  });

  /// `cc:<id>` or `dlna:<udn>`: stable across searches.
  final String id;
  final String name;
  final CastKind kind;
  final CastDeviceType type;

  /// IPv4 address on the local network.
  final String host;
  final int port;
  final String? model;
  final DlnaEndpoints? dlna;

  DateTime lastSeen = DateTime.now();

  @override
  bool operator ==(Object other) => other is CastDevice && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'CastDevice($id, ${kind.name}, ${type.name})';
}

/// One song as the receiver gets it: the address on the phone's relay,
/// its type and what the TV shows.
class CastMedia {
  const CastMedia({
    required this.url,
    required this.contentType,
    required this.title,
    this.artist,
    this.album,
    this.artUrl,
    this.duration,
    this.live = false,
  });

  final String url;
  final String contentType;
  final String title;
  final String? artist;
  final String? album;
  final String? artUrl;
  final Duration? duration;
  final bool live;
}

enum CastPlayerState {
  idle,
  loading,
  buffering,
  playing,
  paused,
  finished,
  failed,
}

/// What the receiver said last.
class CastStatus {
  const CastStatus({
    required this.state,
    this.position = Duration.zero,
    this.duration,
    this.volume,
    this.muted = false,
  });

  final CastPlayerState state;
  final Duration position;
  final Duration? duration;

  /// 0 to 1, null when the receiver did not say.
  final double? volume;
  final bool muted;

  bool get playing =>
      state == CastPlayerState.playing || state == CastPlayerState.buffering;

  CastStatus copyWith({
    CastPlayerState? state,
    Duration? position,
    Duration? duration,
    double? volume,
  }) => CastStatus(
    state: state ?? this.state,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    volume: volume ?? this.volume,
    muted: muted,
  );

  @override
  String toString() =>
      'CastStatus(${state.name}, ${position.inSeconds}s, vol $volume)';
}

/// The link to one receiver. [statuses] ends (done) when the receiver is
/// gone; [close] ends it on purpose.
abstract class CastConnection {
  CastDevice get device;

  Stream<CastStatus> get statuses;

  /// Fires once when the receiver is lost (network, app closed on the TV,
  /// another phone took it).
  Future<void> get lost;

  bool get canSetVolume;

  Future<void> connect();

  Future<void> load(
    CastMedia media, {
    Duration startAt = Duration.zero,
    bool autoplay = true,
  });

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// [level] from 0 to 1.
  Future<void> setVolume(double level);

  /// Ends the link; [stopReceiver] also stops the music on the TV.
  Future<void> close({bool stopReceiver = true});
}

/// A small helper for connections: a completer that completes once.
class LostSignal {
  final _completer = Completer<void>();
  Future<void> get future => _completer.future;
  bool get fired => _completer.isCompleted;
  void fire() {
    if (!_completer.isCompleted) _completer.complete();
  }
}
