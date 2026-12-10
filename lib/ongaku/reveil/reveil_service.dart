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

import 'package:audio_session/audio_session.dart'
    show AndroidAudioAttributes, AndroidAudioContentType, AndroidAudioUsage;
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart'
    show ondeaIsOffline;
import 'package:musify/ongaku/l10n/reveil_strings.dart';
import 'package:musify/ongaku/lecteur/player_fader.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_logic.dart';
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs;
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;
import 'package:musify/services/settings_manager.dart' show languageSetting;

/// The app's player, as the alarm uses it. Replaced by a fake in tests.
abstract class ReveilPlayer {
  const ReveilPlayer();

  /// Music is heard right now.
  bool get playing;

  /// Music plays or is about to (loading counts).
  bool get busy;
  ({String title, String artist}) get nowPlaying;

  /// Replaces the queue by [songs] and plays; false when it failed.
  Future<bool> play(List<Map> songs);
  Future<bool> playRadio(String stationId);
  Future<void> pause();

  /// On: the player sounds on the alarm volume (speaker and headphones,
  /// allowed by « Ne pas déranger »); off: back on the media volume.
  Future<void> setAlarmOutput(bool on);

  /// The rise: the player's own gain, 1 gives it back as it was.
  void setLevel(double level);
}

/// Musify's player.
class HandlerReveilPlayer extends ReveilPlayer {
  const HandlerReveilPlayer();

  AudioPlayer get _player => audioHandler.audioPlayer;

  @override
  bool get playing =>
      _player.playing && _player.processingState == ProcessingState.ready;

  @override
  bool get busy =>
      _player.playing &&
      (_player.processingState == ProcessingState.ready ||
          _player.processingState == ProcessingState.buffering ||
          _player.processingState == ProcessingState.loading);

  @override
  ({String title, String artist}) get nowPlaying {
    final item = audioHandler.mediaItem.valueOrNull;
    return (title: item?.title ?? '', artist: item?.artist ?? '');
  }

  @override
  Future<bool> play(List<Map> songs) async {
    if (songs.isEmpty) return false;
    await audioHandler.addPlaylistToQueue(
      songs,
      replace: true,
      startIndex: 0,
      shuffle: false,
    );
    return true;
  }

  @override
  Future<bool> playRadio(String stationId) async {
    final station = knownStation(stationId);
    if (station == null) return false;
    return playWorldStation(station);
  }

  @override
  Future<void> pause() => audioHandler.pause();

  @override
  Future<void> setAlarmOutput(bool on) async {
    try {
      await _player.setAndroidAudioAttributes(
        AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: on ? AndroidAudioUsage.alarm : AndroidAudioUsage.media,
        ),
      );
    } catch (e) {
      logger.log('Breeze reveil: audio output not changed', error: e);
    }
  }

  @override
  void setLevel(double level) {
    final fader = OndeaPlayerFader.of(_player);
    if (level >= 1) {
      fader
        ..setSleepLevel(1)
        ..restore();
    } else {
      fader.setSleepLevel(level);
    }
  }
}

/// The songs of what an alarm plays. Replaced in tests.
class ReveilLibrary {
  const ReveilLibrary();

  List<Map> get favorites => _maps(userLikedSongsList.value);
  List<Map> get downloads => _maps(userOfflineSongs.value);

  /// The user's playlists: (id, name).
  List<({String id, String name})> get playlists => [
    for (final playlist in userCustomPlaylists.value)
      if ('${playlist['ytid'] ?? ''}'.isNotEmpty)
        (id: '${playlist['ytid']}', name: '${playlist['title'] ?? ''}'),
  ];

  /// Favourite stations: (id, name).
  List<({String id, String name})> get stations => [
    for (final station in favoriteStations())
      (id: station.id, name: station.name),
  ];

  List<Map> playlist(String id) {
    for (final playlist in userCustomPlaylists.value) {
      if ('${playlist['ytid']}' == id) return _maps(playlist['list']);
    }
    return const [];
  }

  /// The mix of the day already made (no network needed), else nothing.
  List<Map> get keptDailyMix {
    try {
      return BreezeDailyMix.kept()?.songs ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// The mix of the day, made now when it is not (network).
  Future<List<Map>> dailyMix() async {
    try {
      final mix = await BreezeDailyMix.today().timeout(
        const Duration(seconds: 8),
      );
      return mix.songs;
    } catch (_) {
      return keptDailyMix;
    }
  }

  bool get online => !ondeaIsOffline();

  static List<Map> _maps(Object? list) => [
    if (list is List)
      for (final item in list)
        if (item is Map) item,
  ];

  /// What [source] plays, without the network.
  List<Map> songsOf(ReveilSource source) => switch (source.kind) {
    ReveilSourceKind.favorites => favorites,
    ReveilSourceKind.downloads => downloads,
    ReveilSourceKind.dailyMix => keptDailyMix,
    ReveilSourceKind.playlist => playlist(source.id),
    ReveilSourceKind.radio => const [],
  };
}

/// Breeze 2.5 « Réveil »: the alarms, kept in the settings box (they join
/// the backups), sent to Android each time they change, and the app's
/// part while one rings.
abstract final class BreezeReveil {
  static const _key = 'breezeAlarms';

  // Replaced in tests.
  static ReveilChannel channel = defaultReveilChannel();
  static ReveilPlayer player = const HandlerReveilPlayer();
  static ReveilLibrary library = const ReveilLibrary();
  static DateTime Function() clock = DateTime.now;

  static final alarms = ValueNotifier<List<ReveilAlarm>>(const []);
  static final status = ValueNotifier<ReveilStatus>(const ReveilStatus());

  /// The alarm that rings, if any (the ringing screen listens).
  static final ringing = ValueNotifier<ReveilRing?>(null);

  /// Called when the focus timer's period changes (lib/ongaku/focus/).
  static void Function(int index)? onFocusPoint;

  static bool _started = false;
  static Timer? _resync;
  static Timer? _beat;
  static Timer? _ramp;
  static bool _owning = false;
  static int _rampStart = 0;
  static AppLifecycleListener? _lifecycle;

  static Box? get _box =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  static void load() {
    alarms.value = ReveilAlarm.listFromJson(_box?.get(_key));
  }

  /// Start of the app (also when Android starts it, with no screen, for
  /// an alarm): reads the alarms, sends them, and joins a ring under way.
  static Future<void> start() async {
    load();
    if (_started) return;
    _started = true;
    channel.listen(
      ReveilListener(
        onRingStart: _onRingStart,
        onRingEnd: _onRingEnd,
        onRingUpdate: (ring) => ringing.value = ring,
        onRingYield: () => unawaited(_release(pause: true)),
        onChanged: () => unawaited(refresh()),
        onFocusPoint: (index) => onFocusPoint?.call(index),
      ),
    );
    if (!channel.supported) return;
    // Downloads change what plays with no network.
    userOfflineSongs.addListener(_later);
    userLikedSongsList.addListener(_later);
    try {
      _lifecycle = AppLifecycleListener(onResume: () => unawaited(refresh()));
    } catch (_) {}
    final ring = await channel.ringState();
    if (ring != null) {
      ringing.value = ring;
      // The alarm started the app to play: tell it at once when it cannot.
      if (ring.phase == 'wait') {
        final answer = await _onRingStart(ring);
        if (answer == 'no') unawaited(channel.dartFailed());
      }
    }
    await sync();
  }

  @visibleForTesting
  static void resetForTests() {
    _started = false;
    _resync?.cancel();
    _beat?.cancel();
    _ramp?.cancel();
    _owning = false;
    _lifecycle?.dispose();
    _lifecycle = null;
    userOfflineSongs.removeListener(_later);
    userLikedSongsList.removeListener(_later);
    alarms.value = const [];
    status.value = const ReveilStatus();
    ringing.value = null;
    channel = defaultReveilChannel();
    player = const HandlerReveilPlayer();
    library = const ReveilLibrary();
    clock = DateTime.now;
  }

  static void _later() {
    if (alarms.value.isEmpty) return;
    _resync?.cancel();
    _resync = Timer(const Duration(seconds: 20), () => unawaited(sync()));
  }

  static ReveilStrings get _strings =>
      ReveilStrings.forLanguage(languageSetting.languageCode);

  /// The name of what [source] plays.
  static String sourceLabel(ReveilSource source, [ReveilStrings? strings]) {
    final s = strings ?? _strings;
    return switch (source.kind) {
      ReveilSourceKind.favorites => s.favorites,
      ReveilSourceKind.downloads => s.downloads,
      ReveilSourceKind.dailyMix => s.dailyMix,
      ReveilSourceKind.playlist =>
        source.name.isEmpty ? s.playlist : source.name,
      ReveilSourceKind.radio => source.name.isEmpty ? s.radio : source.name,
    };
  }

  static ReveilFallback fallbackOf(ReveilAlarm alarm) => reveilFallback(
    chosen: library.songsOf(alarm.source),
    downloads: library.downloads,
    stream: alarm.source.kind == ReveilSourceKind.radio,
  );

  /// Sends the alarms to Android, each with what it plays offline.
  static Future<void> sync({List<int> clearSpent = const []}) async {
    if (!channel.supported) return;
    try {
      final result = await channel.sync(
        reveilNativeJson(
          alarms.value,
          fallbackOf,
          (a) => sourceLabel(a.source),
        ),
        _strings.nativeLabels,
        clearSpent: clearSpent,
      );
      // Once spent ids were cleared, never again in a loop.
      if (result != null) await _take(result, resend: clearSpent.isEmpty);
    } catch (e) {
      logger.log('Breeze reveil: alarms not sent', error: e);
    }
  }

  /// Reads what Android says (coming back to the app, after a ring).
  static Future<void> refresh() async {
    if (!channel.supported) return;
    final result = await channel.status();
    if (result != null) await _take(result);
  }

  static Future<void> _take(ReveilStatus result, {bool resend = true}) async {
    status.value = result;
    // Once-only alarms that rang (or were missed) are turned off.
    final spent = result.spent.toSet();
    if (spent.isEmpty || !resend) return;
    var changed = false;
    final list = [
      for (final alarm in alarms.value)
        if (spent.contains(alarm.id) && alarm.enabled && alarm.once)
          () {
            changed = true;
            return alarm.copyWith(enabled: false);
          }()
        else
          alarm,
    ];
    if (changed) await _store(list);
    await sync(clearSpent: result.spent);
  }

  static Future<void> _store(List<ReveilAlarm> list) async {
    alarms.value = List.unmodifiable(list);
    try {
      await _box?.put(_key, [for (final alarm in list) alarm.toJson()]);
    } catch (e) {
      logger.log('Breeze reveil: alarms not saved', error: e);
    }
  }

  /// Adds or replaces [alarm]; a once-only alarm turned on counts from
  /// now.
  static Future<void> save(ReveilAlarm alarm) async {
    final armed = alarm.enabled && alarm.once
        ? alarm.copyWith(armedAt: clock().millisecondsSinceEpoch)
        : alarm;
    final list = [...alarms.value];
    final index = list.indexWhere((a) => a.id == armed.id);
    if (index < 0) {
      list.add(armed);
    } else {
      list[index] = armed;
    }
    list.sort((a, b) {
      final byTime = (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    await _store(list);
    await channel.cancelSnooze(armed.id);
    await sync();
  }

  static Future<void> toggle(int id, {required bool on}) async {
    for (final alarm in alarms.value) {
      if (alarm.id == id) return save(alarm.copyWith(enabled: on));
    }
  }

  static Future<void> remove(int id) async {
    await _store([
      for (final alarm in alarms.value)
        if (alarm.id != id) alarm,
    ]);
    await channel.cancelSnooze(id);
    await sync();
  }

  /// When [alarm] rings next: Android's own time when it gave one.
  static DateTime? nextRing(ReveilAlarm alarm) {
    if (!alarm.enabled) return null;
    return status.value.next[alarm.id] ?? reveilNextRing(alarm, clock());
  }

  // ------------------------------------------------------------ ringing

  static Future<String> _onRingStart(ReveilRing ring) async {
    ringing.value = ring;
    final answer = reveilAnswer(
      alreadyPlaying: player.busy,
      needsApp: ring.needsApp,
      online: library.online,
    );
    switch (answer) {
      case ReveilAnswer.playing:
        // The music that plays becomes the alarm: same queue, on the
        // alarm volume, rising from near silence.
        await _own(ring);
      case ReveilAnswer.trying:
        unawaited(_tryPlay(ring));
      case ReveilAnswer.no:
        break;
    }
    return answer.name;
  }

  static ReveilAlarm? _alarm(int id) {
    for (final alarm in alarms.value) {
      if (alarm.id == id) return alarm;
    }
    return null;
  }

  static Future<void> _tryPlay(ReveilRing ring) async {
    try {
      final source = _alarm(ring.id)?.source ?? ReveilSource.favorites;
      await _own(ring);
      var ok = false;
      if (source.kind == ReveilSourceKind.radio) {
        ok = await player
            .playRadio(source.id)
            .timeout(const Duration(seconds: 12), onTimeout: () => false);
      } else {
        final chosen = source.kind == ReveilSourceKind.dailyMix
            ? await library.dailyMix()
            : library.songsOf(source);
        final queue = reveilQueue(
          chosen: chosen,
          online: library.online,
          now: clock(),
        );
        if (queue.isNotEmpty && ringing.value?.id == ring.id) {
          ok = await player
              .play(queue)
              .timeout(const Duration(seconds: 12), onTimeout: () => false);
        }
      }
      if (!ok && ringing.value?.id == ring.id) {
        await _release(pause: false);
        await channel.dartFailed();
      }
    } catch (e) {
      logger.log('Breeze reveil: the app could not play', error: e);
      await _release(pause: false);
      await channel.dartFailed();
    }
  }

  /// The app's player is the alarm from now: alarm volume, the rise, and
  /// a word to the alarm every few seconds for as long as music is heard.
  static Future<void> _own(ReveilRing ring) async {
    _owning = true;
    _rampStart = clock().millisecondsSinceEpoch;
    await player.setAlarmOutput(true);
    final ramp = Duration(milliseconds: ring.rampMs);
    player.setLevel(reveilRampGain(Duration.zero, ramp));
    _ramp?.cancel();
    _ramp = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      final elapsed = Duration(
        milliseconds: clock().millisecondsSinceEpoch - _rampStart,
      );
      player.setLevel(reveilRampGain(elapsed, ramp));
      if (elapsed >= ramp) timer.cancel();
    });
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(seconds: 3), (_) => _sayPlaying());
    unawaited(_sayPlaying());
  }

  static Future<void> _sayPlaying() async {
    if (!_owning || !player.playing) return;
    final now = player.nowPlaying;
    final answer = await channel.dartPlaying(now.title, now.artist);
    if (!_owning) return;
    if (answer == 'ok') {
      final ring = ringing.value;
      if (ring != null &&
          (ring.title != now.title ||
              ring.artist != now.artist ||
              ring.phase != 'dart')) {
        ringing.value = ring.copyWith(
          phase: 'dart',
          title: now.title,
          artist: now.artist,
        );
      }
    } else if (answer == 'yield' || answer == 'none') {
      await _release(pause: true);
    }
  }

  /// The app's player stops being the alarm: its gain and its output come
  /// back as they were.
  static Future<void> _release({required bool pause}) async {
    if (!_owning) return;
    _owning = false;
    _beat?.cancel();
    _ramp?.cancel();
    try {
      if (pause) await player.pause();
    } catch (_) {}
    player.setLevel(1);
    await player.setAlarmOutput(false);
  }

  static void _onRingEnd(int id, String reason) {
    ringing.value = null;
    unawaited(_release(pause: true));
    unawaited(refresh());
  }

  /// « Arrêter ».
  static Future<void> stopRing() async {
    await channel.stop();
    // Android answers with ringEnd; without it (tests, a lost message)
    // the screen still closes.
    if (ringing.value != null) _onRingEnd(ringing.value!.id, 'stop');
  }

  /// « Répéter ».
  static Future<void> snoozeRing() async {
    await channel.snooze();
    if (ringing.value != null) _onRingEnd(ringing.value!.id, 'snooze');
  }

  /// « Essayer »: rings now, as it will.
  static Future<void> preview(ReveilAlarm alarm) async {
    await sync();
    await channel.preview(alarm.id);
  }
}
