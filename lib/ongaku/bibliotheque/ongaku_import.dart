/*
 *     Breeze (formerly Ongaku) — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/appid_strings.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

/// « Importer depuis l'ancienne app ». Each application id is a new app
/// for Android, which keeps the data of each apart: Breeze 2.3
/// ([androidApplicationId]) installs next to Breeze 2.0–2.2
/// ([previousAndroidApplicationId]), which installed next to Ongaku
/// ([formerAndroidApplicationId]). The library comes over through the old
/// app's own backup: Breeze's `.ondea` file (Sauvegarde page), or Ongaku's
/// two `.hive` files. The Sauvegarde page reads both; this file picks the
/// old app, opens it and offers the import once, at the first launch.
///
/// Breeze never reads another app's data itself (Android forbids it): it
/// only asks whether the old apps can be opened, through the transfer
/// channel, whose Kotlin side allows these two packages next to the music
/// apps.

/// An app whose library can be imported.
enum OndeaFormerApp {
  /// Breeze 2.0–2.2: its Sauvegarde page exports one `.ondea` file.
  breeze(previousAndroidApplicationId),

  /// Ongaku up to 1.3: Musify's two `.hive` files.
  ongaku(formerAndroidApplicationId);

  const OndeaFormerApp(this.packageName);

  final String packageName;
}

/// The app to import from, given the packages installed: the previous
/// Breeze first (the newest library), otherwise Ongaku, otherwise none.
OndeaFormerApp? ondeaChooseFormerApp(Iterable<String> installed) {
  for (final app in OndeaFormerApp.values) {
    if (installed.contains(app.packageName)) return app;
  }
  return null;
}

/// Path of the Sauvegarde page with the old app's steps first.
const ondeaFormerAppImportPath = '/settings/backup?from=former';

/// Set once the first-launch offer was shown (or the library was not empty).
const _offeredKey = 'breezeFormerAppImportOffered';

const _channel = MethodChannel('ondea/transfer');

/// Which old apps are installed, asked of the transfer channel. Tests
/// replace it.
@visibleForTesting
Future<Set<String>> Function() ondeaInstalledFormerPackages =
    _installedPackages;

Future<Set<String>> _installedPackages() async {
  if (!isAndroidPlatform) return const {};
  try {
    final found = await _channel
        .invokeListMethod<String>('installed', {
          'packages': [
            for (final app in OndeaFormerApp.values) app.packageName,
          ],
        })
        .timeout(const Duration(seconds: 5));
    return {...?found};
  } on PlatformException {
    return const {};
  } on MissingPluginException {
    return const {};
  } on TimeoutException {
    return const {};
  }
}

/// The old app installed on this phone (the previous Breeze first), or
/// null. Always null off Android.
Future<OndeaFormerApp?> ondeaInstalledFormerApp() async {
  try {
    return ondeaChooseFormerApp(await ondeaInstalledFormerPackages());
  } catch (e) {
    logger.log('Breeze: old app lookup failed', error: e);
    return null;
  }
}

/// Opens [app] on its home screen; false when it could not be opened.
Future<bool> ondeaOpenFormerApp(OndeaFormerApp app) async {
  if (!isAndroidPlatform) return false;
  try {
    final opened = await _channel
        .invokeMethod<bool>('open', {'package': app.packageName})
        .timeout(const Duration(seconds: 5));
    return opened ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  } on TimeoutException {
    return false;
  }
}

/// Whether the library already holds something worth keeping.
bool _libraryHasContent() =>
    userLikedSongsList.value.isNotEmpty ||
    userCustomPlaylists.value.isNotEmpty ||
    userPlaylists.value.isNotEmpty;

/// At the first launch, with an empty library and an old app on the phone
/// (the previous Breeze, otherwise Ongaku), offers to bring its library
/// over. Asked once.
Future<void> breezeOfferOngakuImport(BuildContext context) async {
  try {
    final settings = Hive.box('settings');
    if (settings.get(_offeredKey) == true) return;
    if (_libraryHasContent()) {
      await settings.put(_offeredKey, true);
      return;
    }
    final app = await ondeaInstalledFormerApp();
    if (app == null || !context.mounted) return;
    await settings.put(_offeredKey, true);
    final strings = AppIdStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final breeze = app == OndeaFormerApp.breeze;
    final go = await showOndeaDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          FluentIcons.arrow_import_24_regular,
          color: colorScheme.primary,
        ),
        title: Text(
          breeze ? strings.breezeWelcomeTitle : strings.ongakuWelcomeTitle,
        ),
        content: Text(
          breeze ? strings.breezeWelcomeBody : strings.ongakuWelcomeBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.welcomeLater),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.welcomeImport),
          ),
        ],
      ),
    );
    if (go == true && context.mounted) {
      unawaited(context.push(ondeaFormerAppImportPath));
    }
  } catch (e) {
    logger.log('Breeze: old app import offer failed', error: e);
  }
}

/// The « Importer depuis l'ancienne app » row of the Settings: the
/// Sauvegarde page with the old app's steps first.
Widget ondeaFormerAppImportSettingsEntry(BuildContext context) {
  final strings = AppIdStrings.of(context);
  return OngakuSettingsRow(
    title: strings.entry,
    icon: FluentIcons.arrow_import_24_regular,
    description: strings.entryBody,
    onTap: () => context.push(ondeaFormerAppImportPath),
  );
}
