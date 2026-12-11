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
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/bibliotheque/backup_page.dart'
    show ondeaReloadAfterRestore;
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener, registerOndeaBackupBox;
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';
import 'package:musify/ongaku/reprise/resume_binding.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/stats/monthly_service.dart'
    show ondeaMonthlyStats;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaSaveOfflineSongs;
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/services/common_services.dart' show userOfflineSongs;
import 'package:musify/services/io_service.dart' show FilePaths;
import 'package:musify/services/library_merge_service.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlist_download_service.dart'
    show offlinePlaylistService;

/// Why a switch cannot happen now.
enum ProfilSwitchBlock {
  /// Guest mode is on: what plays belongs to nobody's library.
  guest,

  /// Songs are downloading: they would land in the next profile's list.
  downloads,

  /// Another switch, or the synchro, is under way.
  busy,
}

/// Breeze 3.0 « Profils », in the app: the profiles, the switch and what it
/// reloads. The data side is [ProfilsEngine].
abstract final class BreezeProfils {
  static ProfilsEngine engine = ProfilsEngine();

  /// The profiles and the one in use (null before [start]).
  static final registry = ValueNotifier<ProfilsRegistry?>(null);

  /// True while a switch runs (the sheet shows it).
  static final switching = ValueNotifier<bool>(false);

  /// Work that must not run during a switch (the synchro) registers here;
  /// a switch waits for it.
  static Future<void> Function()? awaitIdleWork;

  static BreezeProfil? get current => registry.value?.current;

  static bool get hasSeveral => (registry.value?.profiles.length ?? 0) > 1;

  /// `main.dart` hook, right after Hive opened its boxes and before any
  /// page reads them: finishes a switch cut short, creates the first
  /// profile on the first start of 3.0. Never stops the app.
  static Future<void> start() async {
    try {
      registerOndeaBackupBox(ProfilsEngine.registryBox);
      registry.value = await engine.recover(firstName: _firstName());
    } catch (e, stackTrace) {
      logger.log('Profils: start failed', error: e, stackTrace: stackTrace);
    }
  }

  static bool _wired = false;

  /// After a backup import: the family in the file may put another profile
  /// in use; its device-side keys (downloads list...) come with it.
  static void wire() {
    if (_wired) return;
    _wired = true;
    addOndeaRestoreListener(() => unawaited(_afterImport()));
  }

  static Future<void> _afterImport() async {
    try {
      registry.value = await engine.recover(firstName: _firstName());
      _reloadDeviceSide();
    } catch (e, stackTrace) {
      logger.log('Profils: import', error: e, stackTrace: stackTrace);
    }
  }

  static String _firstName() {
    final code = Hive.isBoxOpen('settings')
        ? Hive.box('settings').get('languageCode')?.toString()
        : null;
    final language = code ?? PlatformDispatcher.instance.locale.languageCode;
    return language == 'fr' ? 'Moi' : 'Me';
  }

  static Future<ProfilsRegistry> _reload() async =>
      registry.value = await engine.load(firstName: _firstName());

  static Future<BreezeProfil?> add({
    required String name,
    int color = 0,
    String emoji = '',
  }) async {
    final profil = await engine.add(name: name, color: color, emoji: emoji);
    await _reload();
    return profil;
  }

  static Future<bool> update(
    String id, {
    String? name,
    int? color,
    String? emoji,
  }) async {
    final done = await engine.update(
      id,
      name: name,
      color: color,
      emoji: emoji,
    );
    await _reload();
    return done;
  }

  /// Deletes profile [id] (not the one in use) and the downloaded files no
  /// other profile keeps. False when it cannot be deleted.
  static Future<bool> delete(String id) async {
    final freed = await engine.delete(id);
    await _reload();
    if (freed == null) return false;
    var files = 0;
    for (final ytid in freed) {
      for (final path in [
        FilePaths.getAudioPath(ytid),
        FilePaths.getArtworkPath(ytid),
      ]) {
        try {
          final file = File(path);
          if (await file.exists()) {
            await file.delete();
            files++;
          }
        } catch (_) {}
      }
    }
    logger.log('Profils: profile deleted, $files files freed');
    return true;
  }

  static ProfilSwitchBlock? switchBlock() {
    if (switching.value) return ProfilSwitchBlock.busy;
    if (OndeaGuestMode.isGuest) return ProfilSwitchBlock.guest;
    final slots = OndeaStorage.instance.slots;
    if (!slots.idle || offlinePlaylistService.activeDownloads.isNotEmpty) {
      return ProfilSwitchBlock.downloads;
    }
    return null;
  }

  /// Puts profile [id] in use: playback stops, the profile in use is
  /// saved, the next one comes in, and the whole app reloads (theme,
  /// library, settings, pages). Returns the reason when it cannot.
  static Future<ProfilSwitchBlock?> switchTo(
    BuildContext context,
    String id,
  ) async {
    final block = switchBlock();
    if (block != null) return block;
    if (registry.value?.active == id) return null;
    switching.value = true;
    try {
      await _quiet();
      registry.value = await engine.switchTo(id);
      await _repairDownloads();
      if (context.mounted) await reloadApp(context);
      _reloadDeviceSide();
      OndeaResume.reattachAfterSwitch();
      logger.log('Profils: switched');
      return null;
    } catch (e, stackTrace) {
      logger.log('Profils: switch failed', error: e, stackTrace: stackTrace);
      // The engine finishes a noted switch at the next start; until then
      // the app shows what the boxes hold now.
      try {
        registry.value = await engine.recover(firstName: _firstName());
        if (context.mounted) await reloadApp(context);
        _reloadDeviceSide();
        OndeaResume.reattachAfterSwitch();
      } catch (_) {}
      rethrow;
    } finally {
      switching.value = false;
    }
  }

  /// Stops the player (its queue is the profile's resume point, written
  /// first). Tests replace it.
  @visibleForTesting
  static Future<void> Function() stopPlayback = _stopPlayback;

  /// Reloads the whole app from the boxes (as after a backup import).
  /// Tests replace it.
  @visibleForTesting
  static Future<void> Function(BuildContext context) reloadApp =
      ondeaReloadAfterRestore;

  static Future<void> _stopPlayback() async {
    await OndeaResume.detachForSwitch();
    try {
      await audioHandler.stop();
      audioHandler.clearQueue();
    } catch (e) {
      logger.log('Profils: stopping playback', error: e);
    }
  }

  /// Stops what writes the profile in use: the player (its last minutes
  /// are counted first), the resume point, downloads list, statistics,
  /// scrobbles, Local Sync and the synchro.
  static Future<void> _quiet() async {
    await stopPlayback();
    await listeningStatsService.prepareForSync();
    await ondeaMonthlyStats.flush();
    await OndeaStorage.instance.flushDownloads();
    try {
      await OndeaScrobbler.instance.flush();
    } catch (_) {}
    await LibraryMergeService.awaitIdle();
    final work = awaitIdleWork;
    if (work != null) await work();
  }

  /// The profile that comes in may list downloads whose file went while
  /// it waited (« Supprimer tous les téléchargements », a new storage
  /// folder): a file found under the song's usual name is linked again,
  /// an entry without a file is dropped.
  static Future<void> _repairDownloads() async {
    try {
      final device = Hive.box('userNoBackup');
      final list = device.get('offlineSongs');
      if (list is! List || list.isEmpty) return;
      final kept = <Object?>[];
      var changed = false;
      for (final entry in list) {
        if (entry is! Map || entry['ytid'] is! String) {
          kept.add(entry);
          continue;
        }
        final path = entry['audioPath'];
        if (path is String && await File(path).exists()) {
          kept.add(entry);
          continue;
        }
        changed = true;
        final ytid = entry['ytid'] as String;
        final usual = FilePaths.getAudioPath(ytid);
        if (await File(usual).exists()) {
          final artwork = FilePaths.getArtworkPath(ytid);
          kept.add({
            ...entry,
            'audioPath': usual,
            'artworkPath': await File(artwork).exists() ? artwork : null,
          });
        }
      }
      if (changed) await device.put('offlineSongs', kept);
    } catch (e) {
      logger.log('Profils: downloads list not checked', error: e);
    }
  }

  /// The device-side lists the reload after an import does not cover.
  static void _reloadDeviceSide() {
    final device = Hive.box('userNoBackup');
    userOfflineSongs.value = List.from(
      device.get('offlineSongs', defaultValue: []),
    );
    offlinePlaylistService.offlinePlaylists.value = List.from(
      device.get('offlinePlaylists', defaultValue: []),
    );
    OndeaStorage.instance.tracker?.refresh();
    try {
      OndeaScrobbler.instance.load();
    } catch (_) {}
  }

  /// Breeze 3.0 hook of Musify's download: when another profile already
  /// downloaded [ytid] and its file is there, the song joins this
  /// profile's list without a second download. True when it did.
  static Future<bool> adoptSharedDownload(String ytid) async {
    final entry = await sharedDownload(ytid);
    if (entry == null) return false;
    userOfflineSongs.value = [
      for (final song in userOfflineSongs.value)
        if (song is! Map || song['ytid'] != ytid) song,
      entry,
    ];
    unawaited(ondeaSaveOfflineSongs());
    return true;
  }

  /// The entry another profile has for [ytid], pointing at the shared
  /// file, or null.
  @visibleForTesting
  static Future<Map?> sharedDownload(String ytid) async {
    if (!hasSeveral) return null;
    try {
      final entry = await engine.downloadElsewhere(ytid);
      if (entry == null) return null;
      final path = FilePaths.getAudioPath(ytid);
      if (!await File(path).exists()) return null;
      return {...entry, 'audioPath': path};
    } catch (_) {
      return null;
    }
  }

  /// Breeze 3.0 hook of Musify's « Supprimer le téléchargement »: the file
  /// stays when another profile keeps the song.
  static Future<bool> keptByAnotherProfile(String ytid) async {
    if (!hasSeveral) return false;
    try {
      final registry = await engine.load();
      final active = registry.active;
      final others = await engine.downloadedByOthers(exclude: active);
      return others.contains(ytid);
    } catch (_) {
      return true;
    }
  }
}
