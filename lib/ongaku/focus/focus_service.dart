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

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/decouverte/sorties_notifications.dart';
import 'package:musify/ongaku/focus/focus_logic.dart';
import 'package:musify/ongaku/l10n/focus_strings.dart';
import 'package:musify/ongaku/lecteur/player_fader.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs, userRecentlyPlayed;
import 'package:musify/services/settings_manager.dart' show languageSetting;
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// The app's player, as the focus timer uses it. Replaced in tests.
abstract class FocusPlayer {
  const FocusPlayer();

  bool get playing;
  Future<bool> play(List<Map> songs);
  Future<bool> playRadio(String stationId);
  Future<void> pause();
  Future<void> resume();

  /// The music's own gain during a break (1: as it was).
  void setLevel(double level);
}

class HandlerFocusPlayer extends FocusPlayer {
  const HandlerFocusPlayer();

  static const _reveil = HandlerReveilPlayer();

  @override
  bool get playing => _reveil.busy;

  @override
  Future<bool> play(List<Map> songs) => _reveil.play(songs);

  @override
  Future<bool> playRadio(String stationId) => _reveil.playRadio(stationId);

  @override
  Future<void> pause() => audioHandler.pause();

  @override
  Future<void> resume() => audioHandler.play();

  @override
  void setLevel(double level) {
    final fader = OndeaPlayerFader.of(audioHandler.audioPlayer);
    if (level >= 1) {
      fader
        ..setSleepLevel(1)
        ..restore();
    } else {
      fader.setSleepLevel(level);
    }
  }
}

/// The one notification of a session: the time left, counted down by
/// Android itself (no update every second).
abstract class FocusNotifier {
  const FocusNotifier();

  Future<void> show({
    required String title,
    required String body,
    DateTime? endsAt,
    bool ongoing = true,
  });
  Future<void> cancel();
}

class NoFocusNotifier extends FocusNotifier {
  const NoFocusNotifier();

  @override
  Future<void> show({
    required String title,
    required String body,
    DateTime? endsAt,
    bool ongoing = true,
  }) async {}

  @override
  Future<void> cancel() async {}
}

class AndroidFocusNotifier extends FocusNotifier {
  const AndroidFocusNotifier();

  static const _id = 7451;
  static const _channelId = 'breeze_focus';

  /// The payload of a tap: opens the focus page.
  static const payload = 'breeze_focus';

  @override
  Future<void> show({
    required String title,
    required String body,
    DateTime? endsAt,
    bool ongoing = true,
  }) async {
    if (!await AndroidSortiesNotifier.ready()) return;
    final strings = FocusStrings.forLanguage(languageSetting.languageCode);
    try {
      await FlutterLocalNotificationsPlugin().show(
        id: _id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            strings.channelName,
            channelDescription: strings.channelDescription,
            importance: Importance.low,
            priority: Priority.low,
            icon: 'ic_launcher_foreground',
            ongoing: ongoing,
            autoCancel: !ongoing,
            onlyAlertOnce: true,
            silent: true,
            playSound: false,
            enableVibration: false,
            category: AndroidNotificationCategory.progress,
            showWhen: endsAt != null,
            when: endsAt?.millisecondsSinceEpoch,
            usesChronometer: endsAt != null,
            chronometerCountDown: endsAt != null,
          ),
        ),
      );
    } catch (e) {
      logger.log('Breeze focus: notification not shown', error: e);
    }
  }

  @override
  Future<void> cancel() async {
    if (!await AndroidSortiesNotifier.ready()) return;
    try {
      await FlutterLocalNotificationsPlugin().cancel(id: _id);
    } catch (_) {}
  }
}

/// The songs the focus timer can play. Replaced in tests.
class FocusLibrary {
  const FocusLibrary();

  static List<Map> _maps(Object? list) => [
    if (list is List)
      for (final item in list)
        if (item is Map) item,
  ];

  /// Favourites, downloads and history: where calm songs are looked for.
  List<Map> get pool => [
    ..._maps(userLikedSongsList.value),
    ..._maps(userOfflineSongs.value),
    ..._maps(userRecentlyPlayed.value).take(200),
  ];

  /// Ids of the downloaded songs.
  Set<String> get downloadedIds => {
    for (final song in _maps(userOfflineSongs.value))
      if ('${song['ytid'] ?? ''}'.isNotEmpty) '${song['ytid']}',
  };

  bool get online => const ReveilLibrary().online;

  TasteProfile? get profile {
    try {
      return OndeaReco.profile();
    } catch (_) {
      return null;
    }
  }

  List<({String id, String name})> get playlists =>
      const ReveilLibrary().playlists;
  List<({String id, String name})> get stations =>
      const ReveilLibrary().stations;
  List<Map> playlist(String id) => const ReveilLibrary().playlist(id);
}

/// Breeze 2.5 « Concentration »: the session under way, kept in the
/// settings box (it comes back when the app is opened again), its chimes
/// set on Android (they ring with the screen off), the music it plays and
/// its one notification.
abstract final class BreezeFocus {
  static const _sessionKey = 'breezeFocusSession';
  static const _prefsKey = 'breezeFocusPrefs';

  // Replaced in tests.
  static ReveilChannel Function() channel = () => BreezeReveil.channel;
  static FocusPlayer player = const HandlerFocusPlayer();
  static FocusNotifier notifier = isAndroidPlatform
      ? const AndroidFocusNotifier()
      : const NoFocusNotifier();
  static FocusLibrary library = const FocusLibrary();
  static DateTime Function() clock = DateTime.now;

  /// The session, null when there is none.
  static final session = ValueNotifier<FocusSession?>(null);

  /// The period under way (phase, round): changes a few times a session,
  /// never every second.
  static final period = ValueNotifier<(FocusPhase, int)?>(null);

  static bool _started = false;
  static Timer? _next;
  static (FocusPhase, int)? _applied;
  static AppLifecycleListener? _lifecycle;

  static Box? get _box =>
      Hive.isBoxOpen('settings') ? Hive.box('settings') : null;

  static FocusStrings get _strings =>
      FocusStrings.forLanguage(languageSetting.languageCode);

  /// The last choices: plan, music, breaks.
  static ({FocusPlan plan, FocusMusic music, FocusBreakMode breakMode})
  get choices {
    final raw = _box?.get(_prefsKey);
    if (raw is! Map) {
      return (
        plan: FocusPlan.classic,
        music: FocusMusic.calm,
        breakMode: FocusBreakMode.pause,
      );
    }
    return (
      plan: FocusPlan.fromJson(raw['plan']),
      music: FocusMusic.fromJson(raw['music']),
      breakMode: raw['break'] == FocusBreakMode.lower.name
          ? FocusBreakMode.lower
          : FocusBreakMode.pause,
    );
  }

  static Future<void> saveChoices({
    required FocusPlan plan,
    required FocusMusic music,
    required FocusBreakMode breakMode,
  }) async {
    try {
      await _box?.put(_prefsKey, {
        'plan': plan.toJson(),
        'music': music.toJson(),
        'break': breakMode.name,
      });
    } catch (_) {}
  }

  /// Start of the app: a session under way comes back where it is.
  static void start() {
    if (_started) return;
    _started = true;
    BreezeReveil.onFocusPoint = (_) => tick();
    try {
      _lifecycle = AppLifecycleListener(onResume: tick);
    } catch (_) {}
    final kept = FocusSession.fromJson(_box?.get(_sessionKey), now: clock());
    if (kept == null) {
      if (_box?.get(_sessionKey) != null) unawaited(_store(null));
      return;
    }
    session.value = kept;
    // Where the music was is unknown: the period's rule applies from now.
    _applied = _key(kept.at(clock()));
    tick();
  }

  @visibleForTesting
  static void resetForTests() {
    _started = false;
    _next?.cancel();
    _next = null;
    _applied = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    session.value = null;
    period.value = null;
    channel = () => BreezeReveil.channel;
    player = const HandlerFocusPlayer();
    notifier = const NoFocusNotifier();
    library = const FocusLibrary();
    clock = DateTime.now;
  }

  static (FocusPhase, int) _key(FocusMoment moment) =>
      (moment.phase, moment.round);

  static Future<void> _store(FocusSession? value) async {
    try {
      if (value == null) {
        await _box?.delete(_sessionKey);
      } else {
        await _box?.put(_sessionKey, value.toJson());
      }
    } catch (e) {
      logger.log('Breeze focus: session not saved', error: e);
    }
  }

  /// The songs of the calm mix, now.
  static List<Map> calmMix() => focusCalmMix(
    pool: library.pool,
    profile: library.profile,
    now: clock(),
    onlyIds: library.online ? null : library.downloadedIds,
  );

  /// Starts a session; false when its music could not start (the timer
  /// runs anyway).
  static Future<bool> begin({
    required FocusPlan plan,
    required FocusMusic music,
    required FocusBreakMode breakMode,
  }) async {
    // Written in the background: the page never waits for the disk.
    unawaited(saveChoices(plan: plan, music: music, breakMode: breakMode));
    final value = FocusSession(
      plan: plan,
      startedAt: clock(),
      music: music,
      breakMode: breakMode,
    );
    session.value = value;
    _applied = (FocusPhase.work, 1);
    unawaited(_store(value));
    await _schedule(value);
    tick();
    return _startMusic(music);
  }

  static Future<bool> _startMusic(FocusMusic music) async {
    try {
      switch (music.kind) {
        case FocusMusicKind.keep:
          if (!player.playing) await player.resume();
          return true;
        case FocusMusicKind.radio:
          return await player.playRadio(music.id);
        case FocusMusicKind.playlist:
          return await player.play(library.playlist(music.id));
        case FocusMusicKind.calm:
          final songs = calmMix();
          if (songs.isEmpty) return false;
          return await player.play(songs);
      }
    } catch (e) {
      logger.log('Breeze focus: music not started', error: e);
      return false;
    }
  }

  /// The chimes, on Android: they ring at each change of period even
  /// with the screen off; nothing is set while paused.
  static Future<void> _schedule(FocusSession? value) async {
    final now = clock();
    final points = [
      if (value != null && !value.paused)
        for (final point in value.points)
          if (point.at.isAfter(now)) point,
    ];
    try {
      await channel().focusSchedule(
        [for (final p in points) p.at.millisecondsSinceEpoch],
        [for (final p in points) p.kind],
      );
    } catch (_) {}
  }

  /// Follows the clock: applies a new period's rule for the music, shows
  /// the notification again and waits for the next change.
  static void tick() {
    _next?.cancel();
    final value = session.value;
    if (value == null) return;
    final now = clock();
    final moment = value.at(now);
    final key = _key(moment);
    period.value = key;
    if (_applied != key) {
      final from = _applied;
      _applied = key;
      _apply(value, from?.$1, moment.phase);
    }
    unawaited(_notify(value, moment));
    final next = value.nextPoint(now);
    if (next != null) {
      _next = Timer(next.at.difference(now), tick);
    }
  }

  /// What the music does when a period starts.
  static void _apply(FocusSession value, FocusPhase? from, FocusPhase to) {
    if (value.music.kind == FocusMusicKind.keep &&
        value.breakMode == FocusBreakMode.pause &&
        to == FocusPhase.rest &&
        !player.playing) {
      return;
    }
    try {
      switch (to) {
        case FocusPhase.rest:
          if (value.breakMode == FocusBreakMode.pause) {
            unawaited(player.pause());
          } else {
            player.setLevel(focusBreakLevel);
          }
        case FocusPhase.work:
          if (from == FocusPhase.rest) {
            if (value.breakMode == FocusBreakMode.pause) {
              unawaited(player.resume());
            } else {
              player.setLevel(1);
            }
          }
        case FocusPhase.done:
          player.setLevel(1);
      }
    } catch (e) {
      logger.log('Breeze focus: music not changed', error: e);
    }
  }

  static Future<void> _notify(FocusSession value, FocusMoment moment) async {
    final s = _strings;
    if (moment.phase == FocusPhase.done) {
      await notifier.show(title: s.done, body: s.doneBody, ongoing: false);
      return;
    }
    final phase = moment.phase == FocusPhase.work ? s.work : s.rest;
    final round = s.roundOf(moment.round, value.plan.rounds);
    await notifier.show(
      title: value.paused ? '$phase · ${s.paused}' : phase,
      body: round,
      endsAt: value.paused ? null : moment.endsAt,
    );
  }

  static Future<void> _replace(FocusSession value) async {
    session.value = value;
    unawaited(_store(value));
    await _schedule(value);
    tick();
  }

  /// « Suspendre »: the timer and the music wait.
  static Future<void> hold() async {
    final value = session.value;
    if (value == null || value.paused) return;
    final moment = value.at(clock());
    if (moment.phase == FocusPhase.done) return;
    await _replace(value.pause(clock()));
    if (moment.phase == FocusPhase.work) unawaited(player.pause());
  }

  /// « Reprendre ».
  static Future<void> resume() async {
    final value = session.value;
    if (value == null || !value.paused) return;
    final moment = value.at(clock());
    await _replace(value.resume(clock()));
    if (moment.phase == FocusPhase.work) unawaited(player.resume());
  }

  /// « Passer »: the next period starts now.
  static Future<void> skip() async {
    final value = session.value;
    if (value == null) return;
    await _replace(value.skip(clock()));
  }

  /// « Arrêter »: the session ends; the music keeps its volume.
  static Future<void> stop() async {
    final value = session.value;
    _next?.cancel();
    session.value = null;
    period.value = null;
    if (value != null && _applied?.$1 == FocusPhase.rest) {
      if (value.breakMode == FocusBreakMode.lower) player.setLevel(1);
    }
    _applied = null;
    unawaited(_store(null));
    await _schedule(null);
    await notifier.cancel();
  }
}
