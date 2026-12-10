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

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// Where the « Sorties » notifications go. Replaced by a fake in tests.
abstract class SortiesNotifier {
  const SortiesNotifier();

  /// Asks Android 13+ for POST_NOTIFICATIONS; true when allowed.
  Future<bool> requestPermission();

  /// Shows [items], grouped under [summary] when there is one.
  Future<void> show(List<SortieNotice> items, SortieNotice? summary);
}

/// Android notifications through flutter_local_notifications: one channel
/// « Sorties », the app's notification icon, one group. A tap opens the
/// app on the release ([onTap] gets its id, '' for the summary).
class AndroidSortiesNotifier extends SortiesNotifier {
  AndroidSortiesNotifier({
    required this.channelName,
    required this.channelDescription,
  });

  String Function() channelName;
  String Function() channelDescription;

  static const _channelId = 'breeze_sorties';
  static const _groupKey = 'breeze.sorties';
  static const _icon = 'ic_launcher_foreground';

  static final _plugin = FlutterLocalNotificationsPlugin();
  static Future<bool>? _ready;

  /// What a tap does, set by the service.
  static void Function(String payload)? onTap;

  /// Breeze 2.3: taps of the app's other notifications (same plugin), by
  /// payload; the updates' one opens the update pop-up.
  static final payloadActions = <String, void Function()>{};

  static void _tapped(String payload) {
    final action = payloadActions[payload];
    if (action != null) {
      action();
    } else {
      onTap?.call(payload);
    }
  }

  static Future<bool> _init() async {
    if (!isAndroidPlatform) return false;
    try {
      final ok = await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(_icon),
        ),
        onDidReceiveNotificationResponse: (response) =>
            _tapped(response.payload ?? ''),
      );
      return ok ?? false;
    } catch (e) {
      logger.log('Breeze sorties: notifications unavailable', error: e);
      return false;
    }
  }

  static Future<bool> ready() => _ready ??= _init();

  /// The release a notification tap launched the app with, if any.
  static Future<String?> launchPayload() async {
    if (!await ready()) return null;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) return null;
      final payload = details.notificationResponse?.payload ?? '';
      final action = payloadActions[payload];
      if (action != null) {
        // Another feature's notification launched the app.
        Timer(const Duration(milliseconds: 600), action);
        return null;
      }
      return payload;
    } catch (_) {
      return null;
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> requestPermission() async {
    if (!await ready()) return false;
    try {
      final granted = await _android?.requestNotificationsPermission();
      return granted ?? false;
    } catch (e) {
      logger.log('Breeze sorties: permission request failed', error: e);
      return false;
    }
  }

  AndroidNotificationDetails _details({bool summary = false}) =>
      AndroidNotificationDetails(
        _channelId,
        channelName(),
        channelDescription: channelDescription(),
        groupKey: _groupKey,
        setAsGroupSummary: summary,
        category: AndroidNotificationCategory.recommendation,
      );

  @override
  Future<void> show(List<SortieNotice> items, SortieNotice? summary) async {
    if (items.isEmpty || !await ready()) return;
    try {
      final enabled = await _android?.areNotificationsEnabled() ?? false;
      if (!enabled) return;
      for (final item in items) {
        await _plugin.show(
          id: item.id,
          title: item.title,
          body: item.body,
          notificationDetails: NotificationDetails(android: _details()),
          payload: item.payload,
        );
      }
      if (summary != null) {
        await _plugin.show(
          id: summary.id,
          title: summary.title,
          body: summary.body,
          notificationDetails: NotificationDetails(
            android: _details(summary: true),
          ),
          payload: summary.payload,
        );
      }
    } catch (e) {
      logger.log('Breeze sorties: notification failed', error: e);
    }
  }
}
