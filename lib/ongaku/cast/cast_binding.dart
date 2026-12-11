/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Diffuser »: the cast wired to Musify's audio handler, and
/// the `Breeze 3.0:` hooks it calls (lib/services/audio_service.dart).
library;

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/constants/clients.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/cast/cast_controller.dart';
import 'package:musify/ongaku/cast/cast_media.dart';
import 'package:musify/ongaku/l10n/cast_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:ongaku_android/diffuser.dart';
import 'package:rxdart/rxdart.dart';

/// The controller, made the first time the output list opens.
BreezeCast breezeCastController() =>
    BreezeCast.instance ??= _create(audioHandler);

BreezeCast _create(MusifyAudioHandler handler) {
  final host = _HandlerHost(handler);
  final cast = BreezeCast(
    host: host,
    resolver: CastMediaResolver(
      headersFor: streamPlaybackHeaders,
      freshUrl: (id) async {
        await invalidateSongStreamCache(id);
        return fetchSongStreamUrl(id, false);
      },
      mp4UrlFor: _mp4Url,
    ),
  );
  host.watch(cast);
  return cast;
}

/// An AAC stream of a YouTube song (for DLNA TVs without WebM/Opus).
Future<String?> _mp4Url(String id) async {
  try {
    final manifest = await getManifestWithFallback(
      ytClient,
      id,
      timeout: const Duration(seconds: 15),
    );
    final mp4 =
        manifest.audioOnly
            .where((s) => s.container.name.toLowerCase() == 'mp4')
            .toList()
          ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    return mp4.isEmpty ? null : mp4.first.url.toString();
  } catch (e) {
    logger.log('Breeze cast: no AAC stream', error: e);
    return null;
  }
}

CastSongInfo castSongInfo(Map song) {
  final id = song['ytid']?.toString() ?? '';
  final item = mapToMediaItem(song);
  final album = song['album']?.toString();
  final art = item.artUri;
  return CastSongInfo(
    id: id,
    title: item.title,
    artist: item.artist,
    album: album == null || album.isEmpty || album == 'null' ? null : album,
    artUri: art,
    duration: item.duration,
    live: song['isLive'] == true,
    youtube: id.isNotEmpty && !isNotYoutubeSongId(id),
  );
}

// ------------------------------------------------------------ hooks

/// `Breeze 3.0:` hook of `_updatePlaybackState`: a TV's play/pause and
/// position while casting.
PlaybackState breezeCastState(
  PlaybackState state,
  List<MediaControl> Function(bool playing) controls,
) {
  final cast = BreezeCast.instance;
  if (cast == null || !BreezeCast.active) return state;
  return cast.adjust(state, controls);
}

final _activeChanges = BehaviorSubject<bool>.seeded(false);

Stream<PositionData>? _positionsOf;
Stream<PositionData>? _positions;

/// `Breeze 3.0:` hook of `positionDataStream` (one stream, built once).
Stream<PositionData> breezeCastPositions(Stream<PositionData> local) {
  if (identical(local, _positionsOf)) return _positions!;
  _positionsOf = local;
  return _positions = _activeChanges.distinct().switchMap((on) {
    final cast = BreezeCast.instance;
    if (!on || cast == null) return local;
    return Stream<PositionData>.periodic(
      const Duration(milliseconds: 500),
      (_) => cast.positionData,
    ).startWith(cast.positionData);
  }).asBroadcastStream();
}

/// `Breeze 3.0:` hook of `currentPositionData`.
PositionData? breezeCastPositionData() =>
    BreezeCast.active ? BreezeCast.instance?.positionData : null;

/// `Breeze 3.0:` hook of `playSong`: null when not casting, else whether
/// the TV or speaker took the song.
Future<bool>? breezeCastLoad(
  Map song,
  String source,
  bool isFile,
  bool playWhenReady,
) {
  final cast = BreezeCast.instance;
  if (cast == null || !BreezeCast.active) return null;
  return cast.loadSong(
    castSongInfo(song),
    source,
    isFile: isFile,
    playWhenReady: playWhenReady,
  );
}

/// `Breeze 3.0:` hooks of play, pause, seek and stop. Null when not
/// casting (the phone's player goes on as usual).
Future<void>? breezeCastPlay() =>
    BreezeCast.active ? BreezeCast.instance!.play() : null;
Future<void>? breezeCastPause() =>
    BreezeCast.active ? BreezeCast.instance!.pause() : null;
Future<void>? breezeCastSeek(Duration position) =>
    BreezeCast.active ? BreezeCast.instance!.seek(position) : null;
Future<void>? breezeCastRestart() =>
    BreezeCast.active ? BreezeCast.instance!.restart() : null;

/// `Breeze 3.0:` the volume keys while casting.
Future<void> breezeCastSetVolumeIndex(int index) async {
  if (!BreezeCast.active) return;
  await BreezeCast.instance!.setVolume(index / BreezeCast.volumeSteps);
}

Future<void> breezeCastAdjustVolume(int direction) async {
  if (!BreezeCast.active || direction == 0) return;
  await BreezeCast.instance!.stepVolume(direction.sign);
}

// ------------------------------------------------------------ host

class _HandlerHost implements CastHost {
  _HandlerHost(this.handler);

  final MusifyAudioHandler handler;
  BreezeCast? _cast;
  String? _subtitle;
  int? _volumeIndex;

  void watch(BreezeCast cast) {
    _cast = cast;
    BreezeCast.session.addListener(() {
      _activeChanges.add(BreezeCast.session.value != null);
      _tagMediaItem(handler.mediaItem.valueOrNull);
    });
    handler.mediaItem.listen(_tagMediaItem);
  }

  BuildContext? get _context =>
      NavigationManager.parentNavigatorKey.currentState?.overlay?.context;

  CastStrings get _strings {
    final context = _context;
    if (context != null) return CastStrings.of(context);
    return CastStrings.forLanguage(
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
  }

  /// « Artiste · Sur Salon » under the title, where Android shows it.
  void _tagMediaItem(MediaItem? item) {
    if (item == null) return;
    final device = BreezeCast.session.value?.device;
    final want = device == null
        ? null
        : [
            if (item.artist?.isNotEmpty ?? false) item.artist,
            _strings.playingOn(device.name),
          ].join(' · ');
    final current = item.displaySubtitle;
    if (current == want) return;
    if (want == null && current != _subtitle) return; // not ours
    _subtitle = want;
    handler.mediaItem.add(item.copyWith(displaySubtitle: want));
  }

  @override
  Duration get localPosition => handler.audioPlayer.position;

  @override
  bool get localPlaying => handler.audioPlayer.playing;

  @override
  Future<void> pauseLocal() => handler.audioPlayer.pause();

  @override
  Future<void> loadCurrent({required bool play}) async {
    final song = handler.currentSong;
    if (song == null) return;
    await handler.playSong(
      song,
      mediaId: song['queueEntryId']?.toString(),
      playWhenReady: play,
    );
  }

  @override
  Future<void> resumeLocal(Duration position, {required bool play}) async {
    if (handler.currentSong == null) return;
    final loaded = await handler.ondeaLoadPaused(position);
    if (loaded && play) await handler.play();
    handler.ondeaRefreshState();
  }

  @override
  void refreshState() => handler.ondeaRefreshState();

  @override
  Future<void> songEnded() async => handler.ondeaCastEnded();

  @override
  void setRemoteVolume(double? level) {
    if (level == null) {
      _volumeIndex = null;
      handler.androidPlaybackInfo.add(LocalAndroidPlaybackInfo());
      return;
    }
    final index = (level * BreezeCast.volumeSteps).round().clamp(
      0,
      BreezeCast.volumeSteps,
    );
    if (index == _volumeIndex) return;
    _volumeIndex = index;
    final canSet = _cast?.canSetVolume ?? false;
    handler.androidPlaybackInfo.add(
      RemoteAndroidPlaybackInfo(
        volumeControlType: canSet
            ? AndroidVolumeControlType.absolute
            : AndroidVolumeControlType.fixed,
        maxVolume: BreezeCast.volumeSteps,
        volume: index,
      ),
    );
  }

  @override
  void notify(CastNotice notice, String deviceName) {
    final overlay = NavigationManager.parentNavigatorKey.currentState?.overlay;
    logger.log('Breeze cast: ${notice.name}');
    if (overlay == null) return;
    final strings = _strings;
    final (text, icon) = switch (notice) {
      CastNotice.connectFailed => (
        strings.connectFailed(deviceName),
        Icons.cast_rounded,
      ),
      CastNotice.lost => (strings.lost(deviceName), Icons.cast_rounded),
      CastNotice.cantPlay => (
        strings.cantPlay(deviceName),
        Icons.error_outline_rounded,
      ),
      CastNotice.skipped => (
        strings.skipped(deviceName),
        Icons.skip_next_rounded,
      ),
    };
    showOndeaBanner(overlay, text, icon: icon);
  }

  @override
  Future<void> keepAwake({required bool on}) =>
      BreezeCastNative.setCasting(on: on);

  @override
  Future<String?> localAddress(String deviceHost) =>
      castLocalAddress(deviceHost);
}

/// The volume bar of the player: the TV or speaker's volume while
/// casting, else [local] (the phone's).
Stream<double> breezeCastVolumes(Stream<double> local) =>
    _activeChanges.distinct().switchMap((on) {
      final cast = BreezeCast.instance;
      if (!on || cast == null) return local;
      late final StreamController<double> controller;
      void push() => controller.add(cast.volume ?? 0.5);
      controller = StreamController<double>(
        onListen: () {
          push();
          cast.revision.addListener(push);
        },
        onCancel: () => cast.revision.removeListener(push),
      );
      return controller.stream.distinct();
    });

/// The volume bar moved while casting: true when the TV or speaker took
/// it.
bool breezeCastSetVolume(double level) {
  final cast = BreezeCast.instance;
  if (cast == null || !BreezeCast.active) return false;
  unawaited(cast.setVolume(level));
  return true;
}
