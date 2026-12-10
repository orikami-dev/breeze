/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Réveil »: what the alarm asks of Android, behind one
/// interface so the logic and the pages are tested with a fake.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:musify/ongaku/decouverte/sorties_notifications.dart';
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// What Android allows, and when each alarm rings next.
@immutable
class ReveilStatus {
  const ReveilStatus({
    this.exact = true,
    this.fullScreen = true,
    this.notifications = true,
    this.next = const {},
    this.spent = const [],
    this.missed = const [],
  });

  /// Alarms ring at the exact minute.
  final bool exact;

  /// The ringing screen may show over the lock screen.
  final bool fullScreen;
  final bool notifications;

  /// Next ring per alarm id, as Android scheduled it.
  final Map<int, DateTime> next;

  /// Once-only alarms that are over.
  final List<int> spent;
  final List<int> missed;

  static ReveilStatus? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final next = <int, DateTime>{};
    final rawNext = raw['next'];
    if (rawNext is Map) {
      for (final entry in rawNext.entries) {
        final id = int.tryParse('${entry.key}');
        final at = entry.value;
        if (id != null && at is int) {
          next[id] = DateTime.fromMillisecondsSinceEpoch(at);
        }
      }
    }
    List<int> ints(Object? list) => [
      if (list is List)
        for (final v in list)
          if (v is int) v,
    ];
    return ReveilStatus(
      exact: raw['exact'] != false,
      fullScreen: raw['fullScreen'] != false,
      notifications: raw['notifications'] != false,
      next: next,
      spent: ints(raw['spent']),
      missed: ints(raw['missed']),
    );
  }
}

/// The alarm that rings.
@immutable
class ReveilRing {
  const ReveilRing({
    required this.id,
    required this.hour,
    required this.minute,
    this.label = '',
    this.startedAt = 0,
    this.rampMs = 60000,
    this.snoozeMinutes = 0,
    this.needsApp = false,
    this.phase = 'wait',
    this.title = '',
    this.artist = '',
    this.preview = false,
  });

  final int id;
  final int hour;
  final int minute;

  /// What plays (« Favoris »).
  final String label;
  final int startedAt;
  final int rampMs;
  final int snoozeMinutes;
  final bool needsApp;

  /// `held` (a phone call), `wait`, `dart` (the app plays) or `native`.
  final String phase;
  final String title;
  final String artist;
  final bool preview;

  bool get snoozable => snoozeMinutes > 0;

  ReveilRing copyWith({String? phase, String? title, String? artist}) =>
      ReveilRing(
        id: id,
        hour: hour,
        minute: minute,
        label: label,
        startedAt: startedAt,
        rampMs: rampMs,
        snoozeMinutes: snoozeMinutes,
        needsApp: needsApp,
        phase: phase ?? this.phase,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        preview: preview,
      );

  static ReveilRing? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! int) return null;
    int number(String key, int fallback) {
      final v = raw[key];
      return v is int ? v : fallback;
    }

    String text(String key) {
      final v = raw[key];
      return v is String ? v : '';
    }

    return ReveilRing(
      id: id,
      hour: number('hour', 0).clamp(0, 23),
      minute: number('minute', 0).clamp(0, 59),
      label: text('label'),
      startedAt: number('startedAt', 0),
      rampMs: number('rampMs', 60000),
      snoozeMinutes: number('snooze', 0),
      needsApp: raw['needsApp'] == true,
      phase: text('phase').isEmpty ? 'wait' : text('phase'),
      title: text('title'),
      artist: text('artist'),
      preview: raw['preview'] == true,
    );
  }
}

/// What Android tells the app.
class ReveilListener {
  const ReveilListener({
    required this.onRingStart,
    required this.onRingEnd,
    required this.onRingUpdate,
    required this.onRingYield,
    required this.onChanged,
    required this.onFocusPoint,
  });

  /// An alarm rings; the answer is `playing`, `trying` or `no`.
  final Future<String> Function(ReveilRing ring) onRingStart;
  final void Function(int id, String reason) onRingEnd;
  final void Function(ReveilRing ring) onRingUpdate;

  /// The alarm's own player took over: the app's player goes quiet.
  final void Function() onRingYield;

  /// Alarms were set again (an alarm rang, the clock changed).
  final void Function() onChanged;
  final void Function(int index) onFocusPoint;
}

abstract class ReveilChannel {
  const ReveilChannel();

  /// False where no alarm can ring (desktop, tests without a fake).
  bool get supported;

  Future<ReveilStatus?> sync(
    String alarmsJson,
    Map<String, String> labels, {
    List<int> clearSpent = const [],
  });
  Future<ReveilStatus?> status();
  Future<void> clearMissed();
  Future<void> cancelSnooze(int id);

  /// [which]: `exact`, `fullScreen`, `notifications` or `app`.
  Future<bool> openSettings(String which);

  /// Asks for the notification permission (Android 13+).
  Future<bool> requestNotifications();
  Future<ReveilRing?> ringState();
  Future<void> stop();
  Future<void> snooze();

  /// The app plays; the answer is `ok`, `yield`, `hold` or `none`.
  Future<String> dartPlaying(String title, String artist);
  Future<void> dartFailed();
  Future<void> preview(int id);
  Future<void> focusSchedule(List<int> times, List<String> kinds);
  Future<void> focusChime(String kind);
  void listen(ReveilListener listener);
}

/// Where nothing rings: every call answers « nothing ».
class NoReveilChannel extends ReveilChannel {
  const NoReveilChannel();

  @override
  bool get supported => false;
  @override
  Future<ReveilStatus?> sync(
    String alarmsJson,
    Map<String, String> labels, {
    List<int> clearSpent = const [],
  }) async => null;
  @override
  Future<ReveilStatus?> status() async => null;
  @override
  Future<void> clearMissed() async {}
  @override
  Future<void> cancelSnooze(int id) async {}
  @override
  Future<bool> openSettings(String which) async => false;
  @override
  Future<bool> requestNotifications() async => false;
  @override
  Future<ReveilRing?> ringState() async => null;
  @override
  Future<void> stop() async {}
  @override
  Future<void> snooze() async {}
  @override
  Future<String> dartPlaying(String title, String artist) async => 'none';
  @override
  Future<void> dartFailed() async {}
  @override
  Future<void> preview(int id) async {}
  @override
  Future<void> focusSchedule(List<int> times, List<String> kinds) async {}
  @override
  Future<void> focusChime(String kind) async {}
  @override
  void listen(ReveilListener listener) {}
}

/// The real one: `packages/ongaku_android` (ReveilChannel.kt).
class AndroidReveilChannel extends ReveilChannel {
  const AndroidReveilChannel();

  static const _channel = MethodChannel('ongaku_android/reveil');

  @override
  bool get supported => true;

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<ReveilStatus?> sync(
    String alarmsJson,
    Map<String, String> labels, {
    List<int> clearSpent = const [],
  }) async => ReveilStatus.fromMap(
    await _call<Object?>('sync', {
      'alarms': alarmsJson,
      'labels': labels,
      'clearSpent': clearSpent,
    }),
  );

  @override
  Future<ReveilStatus?> status() async =>
      ReveilStatus.fromMap(await _call<Object?>('status'));

  @override
  Future<void> clearMissed() => _call<void>('clearMissed');

  @override
  Future<void> cancelSnooze(int id) => _call<void>('cancelSnooze', {'id': id});

  @override
  Future<bool> openSettings(String which) async =>
      await _call<bool>('openSettings', {'which': which}) ?? false;

  @override
  Future<bool> requestNotifications() async {
    if (!await AndroidSortiesNotifier.ready()) return false;
    try {
      final android = FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<ReveilRing?> ringState() async =>
      ReveilRing.fromMap(await _call<Object?>('ringState'));

  @override
  Future<void> stop() => _call<void>('stop');

  @override
  Future<void> snooze() => _call<void>('snooze');

  @override
  Future<String> dartPlaying(String title, String artist) async =>
      await _call<String>('dartPlaying', {'title': title, 'artist': artist}) ??
      'none';

  @override
  Future<void> dartFailed() => _call<void>('dartFailed');

  @override
  Future<void> preview(int id) => _call<void>('preview', {'id': id});

  @override
  Future<void> focusSchedule(List<int> times, List<String> kinds) =>
      _call<void>('focusSchedule', {'times': times, 'kinds': kinds});

  @override
  Future<void> focusChime(String kind) =>
      _call<void>('focusChime', {'kind': kind});

  @override
  void listen(ReveilListener listener) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'ringStart':
          final ring = ReveilRing.fromMap(call.arguments);
          return ring == null ? 'no' : await listener.onRingStart(ring);
        case 'ringEnd':
          final args = call.arguments;
          if (args is Map) {
            final id = args['id'];
            final reason = args['reason'];
            listener.onRingEnd(
              id is int ? id : 0,
              reason is String ? reason : 'stop',
            );
          }
        case 'ringUpdate':
          final ring = ReveilRing.fromMap(call.arguments);
          if (ring != null) listener.onRingUpdate(ring);
        case 'ringYield':
          listener.onRingYield();
        case 'changed':
          listener.onChanged();
        case 'focusPoint':
          final index = call.arguments;
          listener.onFocusPoint(index is int ? index : 0);
      }
      return null;
    });
  }
}

/// The channel of this platform.
ReveilChannel defaultReveilChannel() =>
    isAndroidPlatform ? const AndroidReveilChannel() : const NoReveilChannel();
