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
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/utilities/platform_utils.dart';

/// "Importer depuis Ongaku": Breeze has its own application id
/// (com.orikami.breeze), so Android installs it next to Ongaku and keeps
/// their data apart. Ongaku already saves its library as Musify's two
/// `.hive` files (Settings > "Sauvegarder les données utilisateur"); the
/// Sauvegarde page reads them. This file opens Ongaku and offers the
/// import once, at the first launch.
///
/// Breeze never reads Ongaku's data itself (Android forbids it): it only
/// asks whether Ongaku can be opened, through the transfer channel, whose
/// Kotlin side allows that one package next to the music apps.

/// Path of the Sauvegarde page with the Ongaku steps first.
const ondeaOngakuImportPath = '/settings/backup?from=ongaku';

/// Set once the first-launch offer was shown (or the library was not empty).
const _offeredKey = 'breezeOngakuImportOffered';

const _channel = MethodChannel('ondea/transfer');

/// Whether Ongaku is installed and can be opened. False off Android.
Future<bool> ongakuInstalled() async {
  if (!isAndroidPlatform) return false;
  try {
    final found = await _channel
        .invokeListMethod<String>('installed', {
          'packages': [formerAndroidApplicationId],
        })
        .timeout(const Duration(seconds: 5));
    return found?.contains(formerAndroidApplicationId) ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  } on TimeoutException {
    return false;
  }
}

/// Opens Ongaku on its home screen; false when it could not be opened.
Future<bool> openOngaku() async {
  if (!isAndroidPlatform) return false;
  try {
    final opened = await _channel
        .invokeMethod<bool>('open', {'package': formerAndroidApplicationId})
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

/// At the first launch, with an empty library and Ongaku on the phone,
/// offers to bring Ongaku's library over. Asked once.
Future<void> breezeOfferOngakuImport(BuildContext context) async {
  try {
    final settings = Hive.box('settings');
    if (settings.get(_offeredKey) == true) return;
    if (_libraryHasContent()) {
      await settings.put(_offeredKey, true);
      return;
    }
    if (!await ongakuInstalled() || !context.mounted) return;
    await settings.put(_offeredKey, true);
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          FluentIcons.arrow_import_24_regular,
          color: colorScheme.primary,
        ),
        title: Text(strings.ongakuWelcomeTitle),
        content: Text(strings.ongakuWelcomeBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.ongakuWelcomeLater),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.ongakuWelcomeImport),
          ),
        ],
      ),
    );
    if (go == true && context.mounted) {
      unawaited(context.push(ondeaOngakuImportPath));
    }
  } catch (e) {
    logger.log('Breeze: Ongaku import offer failed', error: e);
  }
}

/// The "Importer depuis Ongaku" row of the Settings.
Widget ondeaOngakuImportSettingsEntry(BuildContext context) {
  final strings = BibliothequeStrings.of(context);
  return OngakuSettingsRow(
    title: strings.ongakuEntry,
    icon: FluentIcons.arrow_import_24_regular,
    description: strings.ongakuEntryBody,
    onTap: () => context.push(ondeaOngakuImportPath),
  );
}
