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

import 'package:musify/ongaku/bibliotheque/backup_page.dart'
    show ondeaBackupPath;
import 'package:musify/ongaku/sauvegarde/auto_backup_notifications.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// Breeze 2.5 at app start (from `ondeaWireZones`): the automatic backup
/// waits a little, then runs if one is due (Android: the folder is a
/// Storage Access Framework folder).
void breezeStartSauvegarde() {
  if (!isAndroidPlatform) return;
  BreezeAutoBackup.notifyUnreachable =
      BreezeAutoBackupNotifications.unreachable;
  BreezeAutoBackupNotifications.onTap(
    () => unawaited(NavigationManager.router.push(ondeaBackupPath)),
  );
  unawaited(BreezeAutoBackup.load().then((_) => BreezeAutoBackup.start()));
}
