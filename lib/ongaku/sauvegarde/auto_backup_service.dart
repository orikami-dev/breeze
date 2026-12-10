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
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_logic.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/services/listening_stats_service.dart';

/// Breeze 2.5 « Sauvegarde automatique »: the same `.breeze` file as
/// « Exporter la bibliothèque » (same boxes, same exclusions: the device's
/// downloads and secrets in `userNoBackup` stay out), written every day,
/// week or month into a folder the user picked.
///
/// When it runs: while the app is open or playing, never in the
/// background on its own. A due backup starts `startDelay` after the app
/// starts, when the app comes back to the screen, and every few hours
/// while music plays. No WorkManager: a music app opened most days gets
/// its backup on time without a background job, a dependency, or battery
/// rules to fight (see the report).

/// Where the settings live: this device only, never in a backup (the
/// folder is a permission of this phone).
const _boxName = 'userNoBackup';
const _key = 'breezeAutoBackup';

@immutable
class AutoBackupConfig {
  const AutoBackupConfig({
    this.enabled = false,
    this.tree,
    this.folderLabel,
    this.frequency = AutoBackupFrequency.weekly,
    this.keep = autoBackupDefaultKeep,
    this.lastAt,
    this.lastSize,
    this.unreachable = false,
    this.notified = false,
    this.written = const [],
  });

  factory AutoBackupConfig.fromMap(Object? raw) {
    if (raw is! Map) return const AutoBackupConfig();
    final keep = raw['keep'];
    final tree = raw['tree'];
    final written = raw['written'];
    return AutoBackupConfig(
      enabled: raw['enabled'] == true,
      tree: tree is String && tree.startsWith('content://') ? tree : null,
      folderLabel: raw['label'] is String ? raw['label'] as String : null,
      frequency: AutoBackupFrequency.parse(raw['frequency']),
      keep: keep is int && keep >= 1 && keep <= 50
          ? keep
          : autoBackupDefaultKeep,
      lastAt: DateTime.tryParse(raw['lastAt']?.toString() ?? '')?.toLocal(),
      lastSize: raw['lastSize'] is int ? raw['lastSize'] as int : null,
      unreachable: raw['unreachable'] == true,
      notified: raw['notified'] == true,
      written: written is List
          ? [for (final name in written) name.toString()]
          : const [],
    );
  }

  final bool enabled;

  /// The `content://` tree URI of the folder.
  final String? tree;
  final String? folderLabel;
  final AutoBackupFrequency frequency;
  final int keep;
  final DateTime? lastAt;
  final int? lastSize;

  /// The folder could not be reached at the last try.
  final bool unreachable;

  /// The one notification about it was shown.
  final bool notified;

  /// Names of the files the app wrote in this folder (its manifest).
  final List<String> written;

  Map<String, Object?> toMap() => {
    'enabled': enabled,
    'tree': tree,
    'label': folderLabel,
    'frequency': frequency.name,
    'keep': keep,
    'lastAt': lastAt?.toUtc().toIso8601String(),
    'lastSize': lastSize,
    'unreachable': unreachable,
    'notified': notified,
    'written': written,
  };

  AutoBackupConfig copyWith({
    bool? enabled,
    String? tree,
    String? folderLabel,
    AutoBackupFrequency? frequency,
    int? keep,
    DateTime? lastAt,
    int? lastSize,
    bool? unreachable,
    bool? notified,
    List<String>? written,
  }) => AutoBackupConfig(
    enabled: enabled ?? this.enabled,
    tree: tree ?? this.tree,
    folderLabel: folderLabel ?? this.folderLabel,
    frequency: frequency ?? this.frequency,
    keep: keep ?? this.keep,
    lastAt: lastAt ?? this.lastAt,
    lastSize: lastSize ?? this.lastSize,
    unreachable: unreachable ?? this.unreachable,
    notified: notified ?? this.notified,
    written: written ?? this.written,
  );
}

enum AutoBackupResult { done, notDue, noFolder, unreachable, failed, busy }

class BreezeAutoBackup {
  BreezeAutoBackup._();

  /// The settings and the last run, for the page.
  static final config = ValueNotifier<AutoBackupConfig>(
    const AutoBackupConfig(),
  );

  /// A backup is being written.
  static final running = ValueNotifier<bool>(false);

  // Replaced in tests.
  static DateTime Function() clock = DateTime.now;
  static BackupFolder Function(String tree) folderFor = ChannelBackupFolder.new;

  /// The library as one backup file. By default the boxes are read here
  /// and put together on another isolate (hashing a large library takes
  /// time the UI should not lose).
  static Future<Uint8List> Function(DateTime now) backupBytes = _backupBytes;

  /// Called once when the folder is first found unreachable.
  static Future<void> Function()? notifyUnreachable;

  static Duration startDelay = const Duration(seconds: 90);

  /// Widget tests: settings kept in memory only (no file work inside a
  /// fake clock).
  @visibleForTesting
  static bool memoryOnly = false;

  /// Records the date shown by « Dernière sauvegarde » (replaced in
  /// widget tests).
  static Future<void> Function(DateTime at) markDone = markOndeaBackupDone;

  /// A failed or unreachable run is not tried again before this.
  static const retryAfter = Duration(hours: 1);

  static bool _loaded = false;
  static DateTime? _lastAttempt;
  static Timer? _startTimer;
  static Timer? _periodic;
  static AppLifecycleListener? _lifecycle;

  /// The default [backupBytes] (tests measure it).
  @visibleForTesting
  static Future<Uint8List> defaultBackupBytes(DateTime now) =>
      _backupBytes(now);

  static Future<Uint8List> _backupBytes(DateTime now) async {
    try {
      await listeningStatsService.flush();
    } catch (_) {}
    final boxes = await ondeaBackupBoxBytes();
    return Isolate.run(() => encodeOndeaBackup(boxes, createdAt: now));
  }

  static Future<Box> _box() async =>
      Hive.isBoxOpen(_boxName) ? Hive.box(_boxName) : Hive.openBox(_boxName);

  static Future<void> load() async {
    if (_loaded || memoryOnly) return;
    try {
      config.value = AutoBackupConfig.fromMap((await _box()).get(_key));
      _loaded = true;
    } catch (e) {
      logger.log('Auto backup: settings unreadable', error: e);
    }
  }

  static Future<void> _save(AutoBackupConfig next) async {
    config.value = next;
    if (memoryOnly) return;
    try {
      await (await _box()).put(_key, next.toMap());
    } catch (e) {
      logger.log('Auto backup: settings not saved', error: e);
    }
  }

  /// At app start (from `ondeaWireZones`).
  static void start() {
    if (_startTimer != null) return;
    _startTimer = Timer(startDelay, () => unawaited(maybeRun()));
    // While music plays for hours, the app may stay open for days.
    _periodic = Timer.periodic(const Duration(hours: 6), (_) {
      unawaited(maybeRun());
    });
    try {
      _lifecycle = AppLifecycleListener(
        onResume: () => Timer(const Duration(seconds: 20), () {
          unawaited(maybeRun());
        }),
      );
    } catch (_) {}
  }

  @visibleForTesting
  static Future<void> resetForTests() async {
    _startTimer?.cancel();
    _periodic?.cancel();
    _lifecycle?.dispose();
    _startTimer = null;
    _periodic = null;
    _lifecycle = null;
    _loaded = false;
    _lastAttempt = null;
    clock = DateTime.now;
    folderFor = ChannelBackupFolder.new;
    backupBytes = _backupBytes;
    notifyUnreachable = null;
    memoryOnly = false;
    markDone = markOndeaBackupDone;
    running.value = false;
    config.value = const AutoBackupConfig();
  }

  // ------------------------------------------------------------- settings

  static Future<void> setEnabled(bool value) async {
    await load();
    await _save(config.value.copyWith(enabled: value));
  }

  static Future<void> setFrequency(AutoBackupFrequency value) async {
    await load();
    await _save(config.value.copyWith(frequency: value));
  }

  static Future<void> setKeep(int value) async {
    await load();
    await _save(config.value.copyWith(keep: value.clamp(1, 50)));
  }

  /// A folder was picked: it replaces the previous one (whose access is
  /// given back) and the manifest starts again, empty.
  static Future<void> setFolder(String tree, {String? label}) async {
    await load();
    final before = config.value;
    if (before.tree != null && before.tree != tree) {
      unawaited(ChannelBackupFolder.release(before.tree!));
    }
    _lastAttempt = null;
    await _save(
      AutoBackupConfig(
        enabled: true,
        tree: tree,
        folderLabel: label ?? await folderFor(tree).label(),
        frequency: before.frequency,
        keep: before.keep,
        lastAt: before.tree == tree ? before.lastAt : null,
        lastSize: before.tree == tree ? before.lastSize : null,
        written: before.tree == tree ? before.written : const [],
      ),
    );
  }

  // ------------------------------------------------------------------ run

  /// Makes a backup when one is due (and the last try was not just now).
  static Future<AutoBackupResult> maybeRun() async {
    await load();
    final c = config.value;
    if (!c.enabled || c.tree == null) return AutoBackupResult.noFolder;
    final now = clock();
    if (!autoBackupDue(last: c.lastAt, now: now, frequency: c.frequency)) {
      return AutoBackupResult.notDue;
    }
    final attempt = _lastAttempt;
    if (attempt != null &&
        now.difference(attempt) < retryAfter &&
        !now.isBefore(attempt)) {
      return AutoBackupResult.notDue;
    }
    return run();
  }

  /// Makes a backup now (« Sauvegarder maintenant », or when due).
  static Future<AutoBackupResult> run() async {
    if (running.value) return AutoBackupResult.busy;
    await load();
    final tree = config.value.tree;
    if (tree == null) return AutoBackupResult.noFolder;
    running.value = true;
    _lastAttempt = clock();
    try {
      return await _run(folderFor(tree));
    } finally {
      running.value = false;
    }
  }

  static Future<AutoBackupResult> _run(BackupFolder folder) async {
    final BackupFolderState state;
    try {
      state = await folder.state();
    } catch (_) {
      return _unreachable();
    }
    if (state != BackupFolderState.ok) return _unreachable();

    final now = clock();
    final name = autoBackupFileName(now);
    final part = '$name$autoBackupPartSuffix';
    try {
      final bytes = await backupBytes(now);
      // Written down before the file exists: a run cut short leaves a
      // `.part` the next run recognises and removes.
      await _save(
        config.value.copyWith(
          written: {...config.value.written, part, name}.toList(),
        ),
      );
      await folder.write(part, Stream.value(bytes));
      if (!await _whole(folder, part, bytes.length)) {
        throw StateError('written file does not read back');
      }
      if (!await folder.rename(part, name)) {
        // Some folders cannot rename: a copy under the final name.
        await folder.copy(part, name);
      }
      if (!await _whole(folder, name, bytes.length)) {
        throw StateError('backup does not read back');
      }
      await _deleteQuietly(folder, part);

      // Only now, with a good new file, the oldest go.
      final entries = await folder.list();
      final names = [for (final entry in entries) entry.name];
      final written = config.value.written.toSet()..remove(part);
      final old = autoBackupsToDelete(
        names: names,
        written: written,
        keep: config.value.keep,
        justWritten: name,
      );
      for (final file in old) {
        if (await _deleteQuietly(folder, file)) written.remove(file);
      }
      // Names no longer in the folder (deleted by the user) are forgotten.
      written.removeWhere((file) => !names.contains(file) && file != name);

      await _save(
        config.value.copyWith(
          lastAt: now,
          lastSize: bytes.length,
          unreachable: false,
          notified: false,
          written: written.toList(),
        ),
      );
      await markDone(now);
      logger.log('Auto backup: saved (${bytes.length} bytes)');
      return AutoBackupResult.done;
    } catch (e) {
      logger.log('Auto backup: failed', error: e);
      await _deleteQuietly(folder, part);
      // A folder that went away during the run.
      try {
        if (await folder.state() != BackupFolderState.ok) {
          return await _unreachable();
        }
      } catch (_) {
        return _unreachable();
      }
      return AutoBackupResult.failed;
    }
  }

  static Future<bool> _whole(BackupFolder folder, String name, int size) async {
    final entries = await folder.list();
    final entry = entries.where((e) => e.name == name).firstOrNull;
    if (entry == null) return false;
    final head = await folder.read(name, maxBytes: autoBackupHeadBytes);
    return autoBackupLooksWhole(head, size: entry.size, expectedSize: size);
  }

  static Future<bool> _deleteQuietly(BackupFolder folder, String name) async {
    try {
      await folder.delete(name);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<AutoBackupResult> _unreachable() async {
    final c = config.value;
    final first = !c.notified;
    await _save(c.copyWith(unreachable: true, notified: true));
    if (first) {
      try {
        await notifyUnreachable?.call();
      } catch (_) {}
    }
    return AutoBackupResult.unreachable;
  }

  /// Checks the folder again (the page opens): clears the notice when it
  /// is back, sets it when it is gone. Never notifies.
  static Future<void> refreshState() async {
    await load();
    final tree = config.value.tree;
    if (tree == null) return;
    BackupFolderState state;
    try {
      state = await folderFor(tree).state();
    } catch (_) {
      state = BackupFolderState.missing;
    }
    final unreachable = state != BackupFolderState.ok;
    if (unreachable != config.value.unreachable) {
      await _save(
        config.value.copyWith(
          unreachable: unreachable,
          notified: unreachable && config.value.notified,
        ),
      );
    }
  }

  /// The automatic backups in the folder, newest first, for the import.
  static Future<List<BackupFolderEntry>> found() async {
    await load();
    final tree = config.value.tree;
    if (tree == null) return const [];
    final folder = folderFor(tree);
    if (await folder.state() != BackupFolderState.ok) return const [];
    final entries = {for (final e in await folder.list()) e.name: e};
    return [
      for (final name in autoBackupsNewestFirst(entries.keys)) entries[name]!,
    ];
  }

  /// The bytes of one automatic backup, for the import.
  static Future<Uint8List> readFound(String name) async {
    final tree = config.value.tree;
    if (tree == null || autoBackupDateOf(name) == null) {
      throw const OndeaBackupException(OndeaBackupError.notBackup);
    }
    return folderFor(tree).read(name, maxBytes: ondeaBackupMaxBytes + 1);
  }
}
