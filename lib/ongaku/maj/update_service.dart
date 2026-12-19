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
import 'dart:convert';
import 'dart:io';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/l10n/android_strings.dart';
import 'package:musify/ongaku/l10n/maj_strings.dart';
import 'package:musify/ongaku/maj/update_check.dart';
import 'package:musify/ongaku/maj/update_download.dart';
import 'package:musify/ongaku/maj/update_flow.dart';
import 'package:musify/ongaku/maj/update_notifications.dart';
import 'package:musify/ongaku/maj/update_popup.dart';
import 'package:musify/ongaku/maj/update_state.dart';
import 'package:musify/ongaku/maj/whats_new.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart'
    show ondeaUpdateRequestTimeout, ongakuUpdateProblem;
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/url_launcher.dart';
import 'package:ondea_storage/ondea_storage.dart' show NetworkKind;
import 'package:ongaku_sound/ongaku_sound.dart';
import 'package:path_provider/path_provider.dart';

/// Breeze 2.3 « Mises à jour »: the quiet check at start, the pop-up, the
/// background download on Wi-Fi and « Quoi de neuf ».
///
/// * At start, « Vérifier au démarrage » on, at most once in 12 hours, not
///   offline nor while « Économiser les données » holds data back: check.json
///   is read. Nothing is said when nothing is new, offline, or when the file
///   cannot be read (a private repository answers 404).
/// * A newer version opens the pop-up a moment after the first frame, once
///   no other dialog or sheet is open (the first-launch import offer goes
///   first).
/// * The choice is remembered in `userNoBackup` (see [BreezeUpdateState]).

/// How check.json answered.
enum BreezeCheckStatus { found, unavailable, failed }

class BreezeCheckResult {
  const BreezeCheckResult(this.status, [this.info]);
  final BreezeCheckStatus status;
  final BreezeUpdateInfo? info;
}

/// Time limits of the small requests (size, notes).
const _headTimeout = Duration(seconds: 5);
const _notesTimeout = Duration(seconds: 8);

/// Reads check.json. A 404 (repository private, file not published yet) is
/// [BreezeCheckStatus.unavailable]: one short line in the logs, nothing
/// else asked. Never throws.
Future<BreezeCheckResult> breezeFetchUpdate(http.Client client) async {
  try {
    final response = await client
        .get(Uri.parse(updateCheckUrl))
        .timeout(ondeaUpdateRequestTimeout);
    if (response.statusCode == 404) {
      logger.log('Breeze update: check.json not available');
      return const BreezeCheckResult(BreezeCheckStatus.unavailable);
    }
    if (response.statusCode != 200 ||
        response.bodyBytes.length > breezeCheckMaxBytes) {
      logger.log('Breeze update: check.json status ${response.statusCode}');
      return const BreezeCheckResult(BreezeCheckStatus.failed);
    }
    final info = parseBreezeUpdateCheck(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    if (info == null) {
      logger.log('Breeze update: check.json refused');
      return const BreezeCheckResult(BreezeCheckStatus.failed);
    }
    return BreezeCheckResult(BreezeCheckStatus.found, info);
  } catch (e) {
    logger.log('Breeze update: check failed', error: e);
    return const BreezeCheckResult(BreezeCheckStatus.failed);
  }
}

/// The APK's size from a HEAD request (GitHub answers with a redirect then
/// the file's length), or null. Short time limit; never throws.
Future<int?> breezeFetchUpdateSize(http.Client client, Uri url) async {
  if (breezeUpdateLink(url.toString()) == null) return null;
  try {
    final response = await client
        .send(http.Request('HEAD', url))
        .timeout(_headTimeout);
    unawaited(response.stream.drain<void>().catchError((_) {}));
    final length =
        int.tryParse(response.headers['content-length'] ?? '') ??
        response.contentLength;
    if (response.statusCode != 200 || length == null) return null;
    return length > 0 && length <= 200 * 1024 * 1024 ? length : null;
  } catch (_) {
    return null;
  }
}

/// The release's notes when check.json has none: `notesurl`, else the
/// GitHub release `v<version>`. Empty when nothing reads. Never throws.
Future<Map<String, List<String>>> breezeFetchUpdateNotes(
  http.Client client,
  BreezeUpdateInfo info,
) async {
  try {
    if (info.notesUrl != null) {
      final response = await client.get(info.notesUrl!).timeout(_notesTimeout);
      if (response.statusCode == 200 &&
          response.bodyBytes.length <= breezeCheckMaxBytes) {
        return breezeNotesFromMarkdown(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        );
      }
      return const {};
    }
    final api = Uri.parse(
      'https://api.github.com/repos/$releaseRepoOwner/$releaseRepoName'
      '/releases/tags/v${info.version}',
    );
    final response = await client
        .get(api, headers: const {'Accept': 'application/vnd.github+json'})
        .timeout(_notesTimeout);
    if (response.statusCode != 200 || response.bodyBytes.length > 256 * 1024) {
      return const {};
    }
    final decoded = json.decode(
      utf8.decode(response.bodyBytes, allowMalformed: true),
    );
    final body = decoded is Map ? decoded['body'] : null;
    return body is String ? breezeNotesFromMarkdown(body) : const {};
  } catch (_) {
    return const {};
  }
}

/// The release page, for « Voir les nouveautés ».
Uri breezeReleasePage(String version) => Uri.parse(
  'https://github.com/$releaseRepoOwner/$releaseRepoName/releases/tag/v$version',
);

/// Whether an update waits (dot on the settings button and the row).
final breezeUpdatePending = ValueNotifier<String?>(null);

/// Name of the downloaded update in the cache folder Android's installer
/// reads (the share sheet's), as in Ongaku's updater.
const breezeUpdateFileName = 'ongaku-update.apk';

class BreezeUpdates {
  BreezeUpdates._();

  /// Replaced in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;
  @visibleForTesting
  static http.Client Function() newClient = http.Client.new;
  @visibleForTesting
  static BreezeUpdateDownloader downloader = const HttpBreezeUpdateDownloader();

  static const _stateKey = 'breezeUpdate';
  static bool _started = false;
  static BreezeUpdateFlow? _flow;
  static bool _popupOpen = false;
  static Future<void> _queue = Future.value();

  static Box? get _box =>
      Hive.isBoxOpen('userNoBackup') ? Hive.box('userNoBackup') : null;

  static BreezeUpdateState get state =>
      BreezeUpdateState.fromJson(_box?.get(_stateKey));

  static set state(BreezeUpdateState value) {
    try {
      _box?.put(_stateKey, value.toJson());
    } catch (e) {
      logger.log('Breeze update: state not saved', error: e);
    }
  }

  static String get _language => languageSetting.languageCode;

  /// « Vérifier au démarrage »: on unless the user turned it off.
  static bool get checksOn => shouldWeCheckUpdates.value != false;

  static bool get _online =>
      !offlineMode.value && ondeaNetwork.value?.kind != NetworkKind.none;

  static bool get _onWifi =>
      ondeaNetwork.value != null && isFreeNetwork(ondeaNetwork.value);

  static bool get _inFront {
    final state = SchedulerBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  static Future<File> _updateFile() async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/share_plus')
      ..createSync(recursive: true);
    return File('${dir.path}/$breezeUpdateFileName');
  }

  /// Breeze 3.1: Android's name of the ABI the app runs as (replaced in
  /// tests): the APK of check.json this phone takes.
  @visibleForTesting
  static String? Function() currentAbi = breezeCurrentAbi;

  /// Ongaku's checks, unchanged: same package, newer version code, same
  /// signing key, and the SHA-256 of check.json when it gives one.
  static Future<String?> _verify(File file, String? sha256) async =>
      ongakuUpdateProblem(
        await OngakuSound.apkInfo(file.path),
        currentCode: ongakuVersionCode,
        expectedSha256: sha256,
      );

  /// The flow of [info]'s version (one at a time). [apk]: the file to
  /// download, when it is not simply the one of the app's ABI (its size
  /// read from the network).
  static BreezeUpdateFlow _flowFor(BreezeUpdateInfo info, [BreezeApk? apk]) {
    final flow = _flow;
    if (flow != null && flow.info.version == info.version) return flow;
    flow?.cancel();
    return _flow = BreezeUpdateFlow(
      info: info,
      apk: apk ?? info.apkFor(currentAbi()),
      downloader: downloader,
      updateFile: _updateFile,
      verify: _verify,
      notifier: const BreezeUpdateNotifications(),
      onReady: (version, sha) {
        state = state.copyWith(
          readyVersion: version,
          readySha256: sha,
          clearWaitWifi: true,
        );
        breezeUpdatePending.value = version;
      },
    );
  }

  /// At app start (after the first frame): « Quoi de neuf » once after an
  /// update, then the quiet check. Never blocks, never throws.
  static Future<void> atStart({bool mayCheck = true}) async {
    if (_started) return;
    _started = true;
    try {
      await _start(mayCheck: mayCheck);
    } catch (e, stackTrace) {
      logger.log('Breeze update at start', error: e, stackTrace: stackTrace);
    }
  }

  static Future<void> _start({required bool mayCheck}) async {
    BreezeUpdateNotifications.onTap(() => unawaited(showPending()));
    // « Quoi de neuf »: once after an update, never on a fresh install.
    final begin = breezeStateAtStart(
      state,
      currentVersion: ongakuVersion,
      notesVersion: breezeBundledNotesVersion,
    );
    var s = begin.state;
    if (begin.dropFile) await _deleteFile();
    state = s;
    final whatsNew = begin.whatsNew;
    if (whatsNew) {
      _enqueue((context) => showBreezeWhatsNew(context, ongakuVersion));
    }

    if (!checksOn) return;
    var info = s.lastInfo;
    final now = clock();
    if (mayCheck &&
        breezeShouldCheckNow(
          lastCheck: s.lastCheck,
          now: now,
          checksOn: checksOn,
          online: _online,
          savingData: ondeaDataMode.saving,
        )) {
      final client = newClient();
      try {
        final result = await breezeFetchUpdate(client);
        s = state.copyWith(lastCheck: now);
        if (result.info != null) {
          info = result.info;
          if (info!.announcementUrl != null) {
            announcementURL.value = info.announcementUrl;
          }
          s = s.copyWith(lastInfo: info);
        }
        state = s;
      } finally {
        client.close();
      }
    }
    await _act(info, manual: false);
  }

  static Future<bool> _readyOnDisk() async {
    try {
      return (await _updateFile()).existsSync();
    } catch (_) {
      return false;
    }
  }

  static Future<void> _deleteFile() async {
    try {
      final file = await _updateFile();
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }

  /// Breeze 3.1: whether [info] has no APK for the ABI this copy runs as
  /// (a 32-bit copy and a release that ships the arm64 APK only): it is
  /// not an update for this phone.
  static bool _notForThisPhone(BreezeUpdateInfo? info) =>
      info != null && info.apkFor(currentAbi()) == null;

  /// Decides and acts on [info]. Returns whether something was offered.
  static Future<bool> _act(
    BreezeUpdateInfo? info, {
    required bool manual,
  }) async {
    if (_notForThisPhone(info)) {
      logger.log('Breeze update: no APK for this phone in ${info!.version}');
      info = null;
    }
    final s = state;
    final action = breezeUpdateDecision(
      info: info,
      currentVersion: ongakuVersion,
      state: s,
      now: clock(),
      metered: ondeaOnMeteredNetwork,
      readyOnDisk: s.readyVersion != null && await _readyOnDisk(),
      manual: manual,
    );
    breezeUpdatePending.value = breezePendingVersion(
      info: info,
      currentVersion: ongakuVersion,
      state: s,
      readyOnDisk: action == BreezeUpdateAction.offerReady,
    );
    if (action == BreezeUpdateAction.none) return false;
    if (action == BreezeUpdateAction.offerReady) {
      final readyInfo =
          info != null &&
              breezeCompareVersions(info.version, s.readyVersion!) == 0
          ? info
          : (s.lastInfo != null &&
                    breezeCompareVersions(
                          s.lastInfo!.version,
                          s.readyVersion!,
                        ) ==
                        0
                ? s.lastInfo!
                : BreezeUpdateInfo(
                    version: s.readyVersion!,
                    sha256: s.readySha256,
                  ));
      _flowFor(readyInfo).markReady();
      _enqueue(
        (context) => _showPopup(context, readyInfo),
        delay: manual ? Duration.zero : const Duration(seconds: 3),
      );
      return true;
    }
    if (action == BreezeUpdateAction.downloadInBackground) {
      unawaited(_flowFor(info!).start());
      return true;
    }
    if (action == BreezeUpdateAction.waitForWifi) {
      _waitForWifi(info!);
      return true;
    }
    final (full, apk) = await _complete(info!);
    if (!manual && !_inFront) {
      unawaited(BreezeUpdateNotifications.available(full.version));
    }
    _enqueue(
      (context) => _showPopup(context, full, apk),
      delay: manual ? Duration.zero : const Duration(seconds: 3),
    );
    return true;
  }

  /// Adds the notes when check.json has none, and the size of this phone's
  /// APK when check.json does not give it.
  static Future<(BreezeUpdateInfo, BreezeApk?)> _complete(
    BreezeUpdateInfo info,
  ) async {
    final apk = info.apkFor(currentAbi());
    if ((apk == null || apk.size != null) && info.notes.isNotEmpty) {
      return (info, apk);
    }
    final client = newClient();
    try {
      final size = apk == null || apk.size != null
          ? null
          : await breezeFetchUpdateSize(client, apk.url);
      final notes = info.notes.isNotEmpty
          ? info.notes
          : await breezeFetchUpdateNotes(client, info);
      return (info.copyWith(notes: notes), apk?.withSize(size));
    } finally {
      client.close();
    }
  }

  static VoidCallback? _wifiListener;

  static void _waitForWifi(BreezeUpdateInfo info) {
    if (_wifiListener != null) return;
    void listener() {
      if (!_onWifi) return;
      ondeaNetwork.removeListener(_wifiListener!);
      _wifiListener = null;
      unawaited(_flowFor(info).start());
    }

    _wifiListener = listener;
    ondeaNetwork.addListener(listener);
  }

  /// Opens the pop-up of what waits (notification tap).
  static Future<void> showPending() async {
    final s = state;
    await _act(s.lastInfo, manual: true);
  }

  /// Paramètres > « Rechercher une mise à jour »: always says what it
  /// found.
  static Future<void> checkNow(BuildContext context) async {
    final strings = MajStrings.of(context);
    showToast(
      context,
      strings.checking,
      icon: FluentIcons.arrow_sync_24_regular,
    );
    final client = newClient();
    BreezeCheckResult result;
    try {
      result = await breezeFetchUpdate(client);
    } finally {
      client.close();
    }
    var s = state.copyWith(lastCheck: clock());
    if (result.info != null) s = s.copyWith(lastInfo: result.info);
    state = s;
    if (!context.mounted) return;
    if (result.info == null) {
      // The file already downloaded can still be offered.
      if (await _act(null, manual: true)) return;
      if (!context.mounted) return;
      showToast(
        context,
        strings.checkFailed,
        icon: FluentIcons.cloud_off_24_regular,
      );
      return;
    }
    if (!await _act(result.info, manual: true) && context.mounted) {
      // Breeze 3.1: a newer version that has no file for this phone yet.
      final notYet =
          _notForThisPhone(result.info) &&
          breezeVersionIsNewer(ongakuVersion, result.info!.version);
      showToast(
        context,
        notYet
            ? AndroidStrings.of(context).updateNotForPhone
            : strings.upToDate,
        icon: notYet
            ? FluentIcons.phone_24_regular
            : FluentIcons.checkmark_circle_24_regular,
      );
    }
  }

  /// Runs [show] once no dialog or sheet is open and the app is in front,
  /// one after the other. Gives up after a few minutes (next start).
  static void _enqueue(
    Future<void> Function(BuildContext context) show, {
    Duration delay = const Duration(seconds: 3),
  }) {
    _queue = _queue.then((_) async {
      await Future<void>.delayed(delay);
      for (var i = 0; i < 120; i++) {
        final context = _freeContext();
        if (context != null) {
          try {
            await show(context);
          } catch (e) {
            logger.log('Breeze update pop-up', error: e);
          }
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
    });
  }

  /// The root navigator's context when nothing is open over the pages.
  static BuildContext? _freeContext() {
    if (!_inFront) return null;
    final navigator = NavigationManager.parentNavigatorKey.currentState;
    if (navigator == null || !navigator.mounted) return null;
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    if (top is PopupRoute) return null;
    return navigator.context;
  }

  static Future<void> _showPopup(
    BuildContext context,
    BreezeUpdateInfo info, [
    BreezeApk? apk,
  ]) async {
    if (_popupOpen) return;
    _popupOpen = true;
    final flow = _flowFor(info, apk);
    BreezePopupResult? result;
    try {
      result = await showOndeaDialog<BreezePopupResult>(
        context: context,
        builder: (dialog) => BreezeUpdatePopup(
          info: info,
          currentVersion: ongakuVersion,
          flow: flow,
          notes: info.notesFor(_language),
          isMetered: () => ondeaOnMeteredNetwork,
          now: clock,
          onInstall: install,
          onOpenNotes: () =>
              unawaited(launchURL(breezeReleasePage(info.version))),
        ),
      );
    } finally {
      _popupOpen = false;
    }
    if (context.mounted) _remember(context, info, flow, result);
  }

  static void _remember(
    BuildContext context,
    BreezeUpdateInfo info,
    BreezeUpdateFlow flow,
    BreezePopupResult? result,
  ) {
    final now = clock();
    final choice = result?.choice ?? BreezePopupChoice.dismissed;
    var s = state;
    switch (choice) {
      case BreezePopupChoice.later:
        s = s.copyWith(
          snoozedVersion: info.version,
          snoozeUntil: breezeSnoozeUntil(result!.later, now),
        );
      case BreezePopupChoice.ignore:
        s = s.copyWith(ignoredVersion: info.version, clearSnooze: true);
        breezeUpdatePending.value = null;
      case BreezePopupChoice.waitWifi:
        s = s.copyWith(waitWifiVersion: info.version);
        _waitForWifi(info);
        showToast(
          context,
          MajStrings.of(context).waitWifiDone,
          icon: FluentIcons.wifi_1_24_regular,
        );
      case BreezePopupChoice.busy:
      case BreezePopupChoice.dismissed:
        if (flow.value.busy) {
          // Still downloading: offer to install once it is done.
          void onDone() {
            if (flow.value.busy) return;
            flow.removeListener(onDone);
            if (flow.value.phase == BreezeFlowPhase.ready) {
              _enqueue((context) => _showPopup(context, info));
            }
          }

          flow.addListener(onDone);
        } else if (flow.value.phase != BreezeFlowPhase.ready) {
          s = s.copyWith(
            snoozedVersion: info.version,
            snoozeUntil: breezeSnoozeUntil(null, now),
          );
        }
    }
    state = s;
  }

  /// « Installer »: Android's installer, after checking the file again.
  static Future<void> install(BuildContext context) async {
    final strings = MajStrings.of(context);
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final file = await _updateFile();
      final s = state;
      final problem = file.existsSync()
          ? await _verify(file, s.readySha256)
          : 'missing';
      if (problem != null) {
        logger.log('Breeze update refused: $problem');
        await _deleteFile();
        state = s.copyWith(clearReady: true);
        _flow = null;
        if (context.mounted) {
          showToast(context, strings.refused);
          Navigator.of(context).pop();
        }
        return;
      }
      if (!await OngakuSound.canInstallApks()) {
        if (context.mounted) showToast(context, strings.allowInstall);
        await OngakuSound.allowInstallApks();
        return;
      }
      final opened = await OngakuSound.installApk(breezeUpdateFileName);
      if (!context.mounted) return;
      if (opened) {
        Navigator.of(context)
            .pop(const BreezePopupResult(BreezePopupChoice.busy));
      } else {
        showToast(context, strings.installFailed);
      }
    } catch (e) {
      logger.log('Breeze update install', error: e);
      if (context.mounted) showToast(context, strings.installFailed);
    }
  }
}
