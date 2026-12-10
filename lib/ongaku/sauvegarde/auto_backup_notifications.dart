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
import 'package:musify/ongaku/l10n/sauvegarde_strings.dart';
import 'package:musify/services/settings_manager.dart' show languageSetting;
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// Breeze 2.5: the one notification « Sauvegarde automatique en pause »,
/// on its own channel « Sauvegarde ». Only when Android already lets the
/// app post notifications: it never asks for the permission. A tap opens
/// the « Sauvegarde et restauration » page.
class BreezeAutoBackupNotifications {
  BreezeAutoBackupNotifications._();

  static const payload = 'breeze:backup';
  static const _channelId = 'breeze_backup';
  static const _id = 2500001;

  static final _plugin = FlutterLocalNotificationsPlugin();

  /// Wires the tap to [open].
  static void onTap(void Function() open) =>
      AndroidSortiesNotifier.payloadActions[payload] = open;

  static Future<void> unreachable() async {
    if (!isAndroidPlatform) return;
    try {
      if (!await AndroidSortiesNotifier.ready()) return;
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (!(await android?.areNotificationsEnabled() ?? false)) return;
      final strings = SauvegardeStrings.forLanguage(
        languageSetting.languageCode,
      );
      await _plugin.show(
        id: _id,
        title: strings.notifyTitle,
        body: strings.notifyBody,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            strings.channelName,
            channelDescription: strings.channelDescription,
            importance: Importance.low,
            priority: Priority.low,
            onlyAlertOnce: true,
            category: AndroidNotificationCategory.status,
          ),
        ),
        payload: payload,
      );
    } catch (e) {
      logger.log('Auto backup: notification failed', error: e);
    }
  }
}
