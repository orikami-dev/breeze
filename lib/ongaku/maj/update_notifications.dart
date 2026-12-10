/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/sorties_notifications.dart';
import 'package:musify/ongaku/l10n/maj_strings.dart';
import 'package:musify/ongaku/maj/update_flow.dart';
import 'package:musify/services/settings_manager.dart' show languageSetting;
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// Breeze 2.3 « Mises à jour »: the update's notifications, on their own
/// channel « Mises à jour ». Only when Android already lets the app post
/// notifications (the « Sorties » switch asks for it): the updates never
/// ask for the permission themselves. A tap opens the app on the pop-up.
class BreezeUpdateNotifications extends BreezeProgressNotifier {
  const BreezeUpdateNotifications();

  /// The payload of a tap (see `AndroidSortiesNotifier.payloadActions`).
  static const payload = 'breeze:update';
  static const _channelId = 'breeze_updates';
  static const _id = 2300001;

  static final _plugin = FlutterLocalNotificationsPlugin();

  static MajStrings get _strings =>
      MajStrings.forLanguage(languageSetting.languageCode);

  /// Wires the tap to [open].
  static void onTap(void Function() open) =>
      AndroidSortiesNotifier.payloadActions[payload] = open;

  static Future<bool> _allowed() async {
    if (!isAndroidPlatform) return false;
    if (!await AndroidSortiesNotifier.ready()) return false;
    try {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.areNotificationsEnabled() ??
          false;
    } catch (_) {
      return false;
    }
  }

  static AndroidNotificationDetails _details({
    bool progress = false,
    int percent = 0,
    bool indeterminate = false,
  }) => AndroidNotificationDetails(
    _channelId,
    _strings.channelName,
    channelDescription: _strings.channelDescription,
    importance: progress ? Importance.low : Importance.defaultImportance,
    priority: progress ? Priority.low : Priority.defaultPriority,
    onlyAlertOnce: true,
    ongoing: progress,
    autoCancel: !progress,
    showProgress: progress,
    maxProgress: 100,
    progress: percent,
    indeterminate: indeterminate,
    category: progress
        ? AndroidNotificationCategory.progress
        : AndroidNotificationCategory.recommendation,
  );

  static Future<void> _show(
    String title,
    String? body,
    AndroidNotificationDetails details,
  ) async {
    if (!await _allowed()) return;
    try {
      await _plugin.show(
        id: _id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(android: details),
        payload: payload,
      );
    } catch (e) {
      logger.log('Breeze update: notification failed', error: e);
    }
  }

  /// « Breeze 2.4 est disponible ».
  static Future<void> available(String version) =>
      _show(_strings.available(version), _strings.notificationBody, _details());

  @override
  Future<void> progress(String version, int received, int? total) {
    final percent = total == null || total <= 0
        ? 0
        : (received * 100 ~/ total).clamp(0, 100);
    return _show(
      _strings.available(version),
      _strings.progress(received, total),
      _details(progress: true, percent: percent, indeterminate: total == null),
    );
  }

  @override
  Future<void> done(String version, {required bool ready}) async {
    if (!await _allowed()) return;
    try {
      await _plugin.cancel(id: _id);
      if (ready) {
        await _show(_strings.ready, _strings.readyBody(version), _details());
      }
    } catch (_) {}
  }
}
