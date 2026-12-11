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
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/ongaku/synchro/synchro_logic.dart';
import 'package:musify/services/library_merge_service.dart';
import 'package:musify/services/local_sync/sync_data.dart' show canonicalSync;
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// What a run did.
enum SynchroResult { done, noFolder, unreachable, busy, notDue, failed }

/// The synchro's settings (this device's; the same for every profile)
/// and, per profile, what the last run saw.
class SynchroConfig {
  const SynchroConfig({
    this.enabled = false,
    this.tree,
    this.label,
    this.unreachable = false,
    this.profiles = const {},
  });

  final bool enabled;

  /// The folder (a `content://` tree), null until one is picked.
  final String? tree;
  final String? label;
  final bool unreachable;

  /// Profile id -> its status.
  final Map<String, SynchroStatus> profiles;

  SynchroStatus statusOf(String id) => profiles[id] ?? const SynchroStatus();

  SynchroConfig copyWith({
    bool? enabled,
    String? tree,
    String? label,
    bool? unreachable,
    Map<String, SynchroStatus>? profiles,
  }) => SynchroConfig(
    enabled: enabled ?? this.enabled,
    tree: tree ?? this.tree,
    label: label ?? this.label,
    unreachable: unreachable ?? this.unreachable,
    profiles: profiles ?? this.profiles,
  );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    if (tree != null) 'tree': tree,
    if (label != null) 'label': label,
    'unreachable': unreachable,
    'profiles': {for (final e in profiles.entries) e.key: e.value.toJson()},
  };

  static SynchroConfig fromJson(Object? raw) {
    if (raw is! Map) return const SynchroConfig();
    final tree = raw['tree'];
    final label = raw['label'];
    final profiles = raw['profiles'];
    return SynchroConfig(
      enabled: raw['enabled'] == true,
      tree: tree is String && tree.startsWith('content://') ? tree : null,
      label: label is String ? label : null,
      unreachable: raw['unreachable'] == true,
      profiles: {
        if (profiles is Map)
          for (final e in profiles.entries)
            if (e.key is String)
              e.key as String: SynchroStatus.fromJson(e.value),
      },
    );
  }
}

class SynchroStatus {
  const SynchroStatus({
    this.lastAt,
    this.devices = const [],
    this.merged = 0,
    this.ignored = 0,
    this.digest,
  });

  /// The last run that went to the end.
  final DateTime? lastAt;

  /// The other devices whose file was read, newest first.
  final List<SynchroDevice> devices;

  /// Files whose changes were merged in the last run (conflicts settled
  /// without a question).
  final int merged;

  /// Files left aside in the last run (damaged, too large, newer app).
  final int ignored;

  /// What this device last wrote, to skip writing the same again.
  final String? digest;

  Map<String, Object?> toJson() => {
    if (lastAt != null) 'lastAt': lastAt!.toUtc().toIso8601String(),
    'devices': [for (final d in devices) d.toJson()],
    'merged': merged,
    'ignored': ignored,
    if (digest != null) 'digest': digest,
  };

  static SynchroStatus fromJson(Object? raw) {
    if (raw is! Map) return const SynchroStatus();
    final devices = raw['devices'];
    int count(Object? v) => v is int && v >= 0 ? v : 0;
    return SynchroStatus(
      lastAt: DateTime.tryParse(raw['lastAt']?.toString() ?? '')?.toLocal(),
      devices: [
        if (devices is List)
          for (final d in devices.take(synchroMaxDevices))
            ?SynchroDevice.fromJson(d),
      ],
      merged: count(raw['merged']),
      ignored: count(raw['ignored']),
      digest: raw['digest'] is String ? raw['digest'] as String : null,
    );
  }
}

/// Breeze 3.0 « Synchro entre appareils » (see `synchro_logic.dart`).
abstract final class BreezeSynchro {
  static const _key = 'breezeSynchro';

  static final config = ValueNotifier<SynchroConfig>(const SynchroConfig());
  static final running = ValueNotifier<bool>(false);

  @visibleForTesting
  static BackupFolder Function(String tree) folderFor = ChannelBackupFolder.new;

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// The profile synchronised: the one in use. Tests replace it.
  @visibleForTesting
  static BreezeProfil Function() profile = _currentProfile;

  static BreezeProfil _currentProfile() =>
      BreezeProfils.current ??
      const BreezeProfil(id: BreezeProfil.mainId, name: 'Moi');

  static bool _loaded = false;
  static DateTime? _lastAuto;
  static Future<SynchroResult>? _run;

  static Box get _box => Hive.box('userNoBackup');

  static Future<void> load() async {
    if (_loaded || !Hive.isBoxOpen('userNoBackup')) return;
    _loaded = true;
    config.value = SynchroConfig.fromJson(_box.get(_key));
  }

  @visibleForTesting
  static void reset() {
    _loaded = false;
    _lastAuto = null;
    _run = null;
    config.value = const SynchroConfig();
    running.value = false;
  }

  /// Tests: a folder chosen, without a run.
  @visibleForTesting
  static Future<void> setEnabledQuietly(String tree) =>
      _save(SynchroConfig(enabled: true, tree: tree));

  static Future<void> _save(SynchroConfig next) async {
    config.value = next;
    if (Hive.isBoxOpen('userNoBackup')) await _box.put(_key, next.toJson());
  }

  static bool _started = false;

  /// Once, at start (`ondea_wiring.dart`): a run a little after the app
  /// opens, one when it leaves the screen, one after a profile switch.
  /// Each at most every few minutes.
  static void start() {
    if (_started || !isAndroidPlatform) return;
    _started = true;
    BreezeProfils.awaitIdleWork = awaitIdle;
    unawaited(load());
    Timer(const Duration(seconds: 20), () => unawaited(maybeRun()));
    AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed ||
            state == AppLifecycleState.paused) {
          unawaited(maybeRun());
        }
      },
    );
    BreezeProfils.registry.addListener(() {
      Timer(const Duration(seconds: 3), () => unawaited(maybeRun()));
    });
  }

  /// Waits for a run under way (a profile switch waits for it).
  static Future<void> awaitIdle() async {
    final run = _run;
    if (run != null) {
      try {
        await run;
      } catch (_) {}
    }
  }

  static Future<void> setEnabled(bool value) async {
    await load();
    await _save(config.value.copyWith(enabled: value));
    if (value) unawaited(run());
  }

  /// A folder was picked: it replaces the previous one.
  static Future<void> setFolder(String tree) async {
    await load();
    // The access to an earlier folder is kept: the automatic backup may
    // use it.
    final before = config.value;
    String? label;
    try {
      label = await folderFor(tree).label();
    } catch (_) {}
    await _save(
      SynchroConfig(
        enabled: true,
        tree: tree,
        label: label,
        // Another folder: what was seen in the old one no longer counts.
        profiles: before.tree == tree ? before.profiles : const {},
      ),
    );
    unawaited(run());
  }

  /// Runs when due (opening, leaving the app, after a switch).
  static Future<SynchroResult> maybeRun() async {
    await load();
    final c = config.value;
    if (!c.enabled || c.tree == null) return SynchroResult.noFolder;
    final now = clock();
    final last = c.statusOf(profile().id).lastAt;
    final auto = _lastAuto;
    if (!synchroDue(lastRun: last, now: now) ||
        (auto != null && !synchroDue(lastRun: auto, now: now))) {
      return SynchroResult.notDue;
    }
    _lastAuto = now;
    return run();
  }

  /// « Synchroniser maintenant ».
  static Future<SynchroResult> run() {
    final current = _run;
    if (current != null) return current;
    if (BreezeProfils.switching.value) return Future.value(SynchroResult.busy);
    final future = _guarded();
    _run = future;
    return future.whenComplete(() => _run = null);
  }

  static Future<SynchroResult> _guarded() async {
    await load();
    final tree = config.value.tree;
    if (!config.value.enabled || tree == null) return SynchroResult.noFolder;
    running.value = true;
    try {
      return await _runIn(folderFor(tree));
    } catch (e) {
      logger.log('Synchro: failed', error: e);
      return SynchroResult.failed;
    } finally {
      running.value = false;
    }
  }

  static Future<SynchroResult> _runIn(BackupFolder folder) async {
    try {
      if (await folder.state() != BackupFolderState.ok) {
        await _save(config.value.copyWith(unreachable: true));
        return SynchroResult.unreachable;
      }
    } catch (_) {
      await _save(config.value.copyWith(unreachable: true));
      return SynchroResult.unreachable;
    }
    final me = profile();
    final key = profilSyncKey(me.name);
    final myTag = synchroDeviceTag(LibraryMergeService.deviceId);
    final myName = synchroFileName(key, myTag);

    final entries = await folder.list();
    final others =
        [
          for (final entry in entries)
            if (synchroDeviceOf(entry.name, key) case final tag?
                when tag != myTag)
              entry,
        ]..sort(
          (a, b) =>
              (b.modified ?? DateTime(0)).compareTo(a.modified ?? DateTime(0)),
        );

    var merged = 0;
    var ignored = 0;
    final devices = <SynchroDevice>[];
    for (final entry in others.take(synchroMaxDevices)) {
      if (entry.size > synchroMaxFileBytes) {
        ignored++;
        continue;
      }
      try {
        final bytes = await folder.read(
          entry.name,
          maxBytes: synchroMaxFileBytes + 1,
        );
        final name = entry.name;
        final now = clock();
        final file = await Isolate.run(
          () => decodeSynchroFile(bytes, name: name, profile: key, now: now),
        );
        final result = await LibraryMergeService.mergeLibrary(file.library);
        if (result.changed.isNotEmpty) merged++;
        devices.add(SynchroDevice(tag: file.device, writtenAt: file.writtenAt));
      } catch (e) {
        // Damaged, cut short by the cloud app, hostile or from a newer
        // app: left aside, the others still count.
        ignored++;
        logger.log('Synchro: a file was left aside', error: e);
      }
    }

    // This device's file, only when the library changed since the last.
    final library = await LibraryMergeService.exportLibrary();
    final digest = sha256
        .convert(utf8.encode(canonicalSync(library)))
        .toString();
    final status = config.value.statusOf(me.id);
    final mine = entries.any((e) => e.name == myName);
    if (!mine || status.digest != digest) {
      final file = SynchroFile(
        device: myTag,
        profile: key,
        profileName: me.name,
        writtenAt: clock(),
        library: library,
      );
      final bytes = await Isolate.run(file.encode);
      await _write(folder, myName, bytes);
    }

    // This device's files for names no profile has any more (renamed or
    // deleted): the other devices would read them for ever.
    final keys = {
      key,
      for (final p in BreezeProfils.registry.value?.profiles ?? const [])
        profilSyncKey(p.name),
    };
    for (final entry in entries) {
      final parts = synchroNameParts(entry.name);
      if (parts != null &&
          parts.device == myTag &&
          !keys.contains(parts.profile)) {
        try {
          await folder.delete(entry.name);
        } catch (_) {}
      }
    }

    devices.sort((a, b) => b.writtenAt.compareTo(a.writtenAt));
    await _save(
      config.value.copyWith(
        unreachable: false,
        profiles: {
          ...config.value.profiles,
          me.id: SynchroStatus(
            lastAt: clock(),
            devices: devices,
            merged: merged,
            ignored: ignored,
            digest: digest,
          ),
        },
      ),
    );
    logger.log(
      'Synchro: ${devices.length} devices read, $merged merged, '
      '$ignored left aside',
    );
    return SynchroResult.done;
  }

  /// Written under a temporary name, then renamed: another device never
  /// reads half a file (some folders cannot rename: then a copy).
  static Future<void> _write(
    BackupFolder folder,
    String name,
    Uint8List bytes,
  ) async {
    final part = '$name.part';
    try {
      await folder.write(part, Stream.value(bytes));
      if (!await folder.rename(part, name)) {
        await folder.copy(part, name);
        await folder.delete(part);
      }
    } catch (_) {
      try {
        await folder.delete(part);
      } catch (_) {}
      rethrow;
    }
  }
}
