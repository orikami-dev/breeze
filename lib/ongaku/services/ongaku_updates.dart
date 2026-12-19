/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/maj/update_check.dart'
    show BreezeApk, breezeCurrentAbi, breezeUpdateInfoFrom, breezeUpdateLink;
import 'package:musify/ongaku/maj/update_service.dart' show BreezeUpdates;
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/update_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/auto_format_text.dart';
import 'package:ongaku_sound/ongaku_sound.dart';
import 'package:path_provider/path_provider.dart';

/// Settings > Rechercher une mise à jour: always says what it found.
/// Breeze 2.3: the update pop-up (maj/update_service.dart).
Future<void> ongakuCheckUpdatesNow(BuildContext context) =>
    BreezeUpdates.checkNow(context);

/// « Vérifier au démarrage » is on for new installs. Breeze 2.3: only the
/// default changes (no choice stored yet); a switch the user turned off
/// stays off. (Up to 2.2 this turned it on once, whatever it was.)
void ongakuEnableAutoUpdatesOnce() {
  try {
    final settings = Hive.box('settings');
    if (settings.get('shouldWeCheckUpdates') != null) return;
    settings
      ..put('ongakuAutoUpdatesOn', true)
      ..put('shouldWeCheckUpdates', true);
    shouldWeCheckUpdates.value = true;
  } catch (e) {
    logger.log('Breeze auto updates', error: e);
  }
}

/// Name of the downloaded update, in the cache folder Android's installer
/// can read (the one the share sheet uses).
const _updateFile = 'ongaku-update.apk';

/// Time limit of the check.json and release notes requests.
const ondeaUpdateRequestTimeout = Duration(seconds: 12);

/// The update's APK is far smaller; a bigger answer is not the update.
const ondeaUpdateMaxBytes = 200 * 1024 * 1024;

/// A download that sends nothing for this long is given up.
const ondeaUpdateIdleTimeout = Duration(seconds: 30);

/// And one that takes longer than this in all.
const ondeaUpdateTotalTimeout = Duration(minutes: 15);

final _dottedVersion = RegExp(r'^\d{1,6}(\.\d{1,6}){0,3}$');
const _checkLinks = ['url', 'arm64url', 'announcementurl', 'notesurl'];

/// Links the app downloads or reads: GitHub's hosts only (Breeze 2.3).
const _githubLinks = {'url', 'arm64url', 'notesurl'};

/// check.json as the app accepts it, or null: a map whose `version` is made
/// of dotted numbers and whose links (`url`, `arm64url`, `announcementurl`,
/// `notesurl`) are https, when present; the ones the app downloads or reads
/// on GitHub's hosts (`breezeUpdateHosts`). A file that is not what the release writes is
/// refused whole, so no link of it is downloaded or opened.
Map<String, dynamic>? ondeaValidUpdateCheck(Object? decoded) {
  if (decoded is! Map) return null;
  final map = <String, dynamic>{};
  for (final entry in decoded.entries) {
    if (entry.key is String) map[entry.key as String] = entry.value;
  }
  final version = map['version'];
  if ((version is! String && version is! num) ||
      !_dottedVersion.hasMatch('$version')) {
    return null;
  }
  for (final key in _checkLinks) {
    final link = map[key];
    if (link == null) continue;
    if (ondeaHttpsUri(link) == null) return null;
    if (_githubLinks.contains(key) && breezeUpdateLink(link) == null) {
      return null;
    }
  }
  return map;
}

/// Breeze 3.1: the APK of [check] (check.json) for the ABI this copy of the
/// app runs as, or null when it has none: one rule for Musify's dialog and
/// the pop-up (`BreezeUpdateInfo.apkFor`).
BreezeApk? ondeaUpdateApk(Map<String, dynamic> check, {String? abi}) =>
    breezeUpdateInfoFrom(check)?.apkFor(abi ?? breezeCurrentAbi());

/// Downloads [url] into [target]: https only, an answer of 200, at most
/// [maxBytes], and given up when the server stalls. The file is written
/// next to [target] first and only takes its name once complete, so a
/// broken download never stands where a checked update is expected.
/// Throws on any failure (and leaves no partial file behind).
@visibleForTesting
Future<void> ondeaDownloadUpdate(
  Uri url,
  File target, {
  http.Client? client,
  int maxBytes = ondeaUpdateMaxBytes,
  Duration idleTimeout = ondeaUpdateIdleTimeout,
  Duration totalTimeout = ondeaUpdateTotalTimeout,
}) async {
  if (ondeaHttpsUri(url.toString()) == null) {
    throw ArgumentError('update link is not https');
  }
  final c = client ?? http.Client();
  final part = File('${target.path}.part');
  try {
    await () async {
      final response = await c
          .send(http.Request('GET', url))
          .timeout(ondeaUpdateRequestTimeout);
      if (response.statusCode != 200) {
        throw HttpException('status ${response.statusCode}', uri: url);
      }
      final announced = response.contentLength;
      if (announced != null && announced > maxBytes) {
        throw const FileSystemException('update too large');
      }
      final sink = part.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.stream.timeout(idleTimeout)) {
          received += chunk.length;
          if (received > maxBytes) {
            throw const FileSystemException('update too large');
          }
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
    }().timeout(totalTimeout);
    await part.rename(target.path);
  } catch (_) {
    try {
      if (part.existsSync()) part.deleteSync();
    } catch (_) {}
    rethrow;
  } finally {
    if (client == null) c.close();
  }
}

/// Whether an update is being downloaded, checked or offered: a second
/// check (the automatic one and the settings button, or two taps) leaves it
/// to the first instead of writing over the file the first one checked.
bool _offering = false;

/// Why a downloaded APK must not be installed, or null when it can be: it
/// must be Ongaku, newer than this version, signed with the same key as
/// the installed app and, when check.json gives one, have that SHA-256.
/// Breeze 2.3: also used by the update pop-up (maj/update_service.dart).
String? ongakuUpdateProblem(
  Map<String, Object?> info, {
  required int currentCode,
  String? expectedSha256,
}) {
  final signers = (info['signers'] as List?)?.map((e) => '$e').toSet() ?? {};
  final installed =
      (info['installedSigners'] as List?)?.map((e) => '$e').toSet() ?? {};
  if (info['package'] == null || info['package'] != info['installedPackage']) {
    return 'not Breeze';
  }
  if (signers.isEmpty ||
      signers.length != installed.length ||
      !signers.containsAll(installed)) {
    return 'not signed with the same key';
  }
  final code = (info['versionCode'] as num?)?.toInt() ?? 0;
  if (code <= currentCode) return 'not newer';
  final expected = expectedSha256?.trim().toLowerCase() ?? '';
  if (expected.isNotEmpty && info['sha256'] != expected) {
    return 'sha256 does not match';
  }
  return null;
}

/// Ongaku's update: downloads the new version, checks it (same signing
/// key, newer, the SHA-256 from check.json), then offers to install it.
/// Android still asks the user before installing. Returns false when the
/// download failed, so Musify's dialog (download in the browser) shows.
Future<bool> ongakuOfferUpdate(
  Map<String, dynamic> check,
  String version,
  String notes,
) async {
  if (kIsWeb || !Platform.isAndroid) return false;
  if (_offering) return true;
  _offering = true;
  try {
    return await _offerUpdate(check, version, notes);
  } finally {
    _offering = false;
  }
}

Future<bool> _offerUpdate(
  Map<String, dynamic> check,
  String version,
  String notes,
) async {
  final File file;
  try {
    final dir = Directory('${(await getTemporaryDirectory()).path}/share_plus')
      ..createSync(recursive: true);
    file = File('${dir.path}/$_updateFile');
    final url = ondeaHttpsUri(await getDownloadUrl(check));
    if (url == null) {
      // No https link for this phone: nothing to download or to open.
      logger.log('Breeze update: no https download link');
      return true;
    }
    await ondeaDownloadUpdate(url, file);
  } catch (e, stackTrace) {
    logger.log('Breeze update download', error: e, stackTrace: stackTrace);
    return false;
  }

  final context = NavigationManager().context;
  final strings = OngakuStrings.of(context);
  // Breeze 3.1: the checksum of the same file as the link (this ABI's).
  final expected = ondeaUpdateApk(check)?.sha256;
  String? problem;
  try {
    problem = ongakuUpdateProblem(
      await OngakuSound.apkInfo(file.path),
      currentCode: ongakuVersionCode,
      expectedSha256: expected,
    );
  } catch (e) {
    problem = 'unreadable ($e)';
  }
  if (problem != null) {
    logger.log('Breeze update refused: $problem');
    try {
      file.deleteSync();
    } catch (_) {}
    if (context.mounted) showToast(context, strings.updateRefused);
    return true;
  }
  if (!context.mounted) return true;
  await showOndeaDialog<void>(
    context: context,
    builder: (dialogContext) => _UpdateReady(version: version, notes: notes),
  );
  return true;
}

class _UpdateReady extends StatelessWidget {
  const _UpdateReady({required this.version, required this.notes});

  final String version;
  final String notes;

  Future<void> _install(BuildContext context) async {
    final strings = OngakuStrings.of(context);
    if (!await OngakuSound.canInstallApks()) {
      if (context.mounted) showToast(context, strings.updateAllow);
      await OngakuSound.allowInstallApks();
      return;
    }
    final opened = await OngakuSound.installApk(_updateFile);
    if (!context.mounted) return;
    if (opened) {
      Navigator.of(context).pop();
    } else {
      showToast(context, strings.updateInstallFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(
        FluentIcons.arrow_download_24_regular,
        color: colorScheme.primary,
        size: 32,
      ),
      title: Text(strings.updateReady(version)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.updateChecked,
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          if (notes.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height / 3,
              ),
              child: SingleChildScrollView(child: AutoFormatText(text: notes)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.updateLater),
        ),
        FilledButton(
          onPressed: () => _install(context),
          child: Text(strings.updateInstall),
        ),
      ],
    );
  }
}
