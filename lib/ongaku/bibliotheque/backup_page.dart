/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/android/app_language.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart';
import 'package:musify/ongaku/bibliotheque/ongaku_import.dart';
import 'package:musify/ongaku/home/home_layout.dart' show OndeaHomeLayout;
import 'package:musify/ongaku/l10n/appid_strings.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/l10n/sauvegarde_strings.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_section.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_service.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/ongaku/screens/ongaku_library_page.dart'
    show ongakuReloadLibraryLayout;
import 'package:musify/ongaku/sound/sound_math.dart' show SoundLayer;
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_hidden_settings.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/screens/search_page.dart'
    show reloadSearchHistoryFromStorage;
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Path of the backup page, under Settings.
const ondeaBackupPath = '/settings/backup';

/// After this long, the page suggests a new backup.
const _staleAfter = Duration(days: 30);

/// Bumped when a backup is made, so the settings row shows the new date.
final _lastBackupChanged = ValueNotifier<int>(0);

/// The "Sauvegarde et restauration" row, for "À propos et aide" or
/// "Stockage": opens [OndeaBackupPage] and shows the last backup's date.
Widget ondeaBackupSettingsEntry(BuildContext context) =>
    const _BackupSettingsEntry();

class _BackupSettingsEntry extends StatelessWidget {
  const _BackupSettingsEntry();

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: _lastBackupChanged,
      builder: (context, _, _) {
        final last = ondeaLastBackupAt();
        return OngakuSettingsRow(
          title: strings.backupEntry,
          icon: FluentIcons.cloud_arrow_up_24_regular,
          description: last == null
              ? strings.backupEntryNever
              : strings.backupEntryLast(_date(context, last)),
          onTap: () => context.push(ondeaBackupPath),
        );
      },
    );
  }
}

/// "Sauvegarde": the whole library in one file, out and back in.
class OndeaBackupPage extends StatefulWidget {
  const OndeaBackupPage({super.key, this.fromFormerApp = false});

  /// Opened from « Importer depuis l'ancienne app »: its steps come first.
  final bool fromFormerApp;

  @override
  State<OndeaBackupPage> createState() => _OndeaBackupPageState();
}

enum _Task { export, share, import, undo }

class _OndeaBackupPageState extends State<OndeaBackupPage> {
  _Task? _busy;
  DateTime? _undoSince;

  /// The old app on this phone (Breeze 2.2 first, otherwise Ongaku).
  OndeaFormerApp? _formerApp;

  /// Breeze 2.5: automatic backups found in the chosen folder.
  List<BackupFolderEntry> _found = const [];

  @override
  void initState() {
    super.initState();
    _refreshUndo();
    _refreshFound();
    ondeaInstalledFormerApp().then((app) {
      if (mounted && app != null) setState(() => _formerApp = app);
    });
  }

  Future<void> _refreshUndo() async {
    final since = await ondeaUndoAvailableSince();
    if (mounted) setState(() => _undoSince = since);
  }

  Future<void> _refreshFound() async {
    if (!breezeAutoBackupAvailable()) return;
    try {
      final found = await BreezeAutoBackup.found();
      if (mounted) setState(() => _found = found);
    } catch (_) {
      // Folder unreachable: the section says so.
    }
  }

  /// Breeze 2.5: restores one of the automatic backups of the folder,
  /// through the same checks and confirmation as a picked file.
  Future<void> _importAuto() => _run(_Task.import, () async {
    final strings = BibliothequeStrings.of(context);
    final name = await showBreezeAutoBackupPicker(context, _found);
    if (name == null || !mounted) return;
    final OndeaBackup backup;
    try {
      backup = await readOndeaBackup(await BreezeAutoBackup.readFound(name));
    } on OndeaBackupException catch (e) {
      if (mounted) {
        showToast(
          context,
          e.error == OndeaBackupError.newer
              ? strings.restoreNewer
              : strings.restoreInvalid,
        );
      }
      return;
    } catch (e, stackTrace) {
      logger.log('Backup: reading failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.restoreInvalid);
      return;
    }
    if (!mounted || !await _confirmRestore(backup)) return;
    try {
      await listeningStatsService.flush();
      await restoreOndeaBackup(backup);
    } catch (e, stackTrace) {
      logger.log('Backup: restore failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.restoreFailed);
      return;
    }
    await _afterRestore(strings);
  });

  Future<void> _run(_Task task, Future<void> Function() body) async {
    if (_busy != null) return;
    setState(() => _busy = task);
    try {
      await body();
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// The library as it is now, with the listening time not yet written.
  Future<Uint8List> _backup() async {
    await listeningStatsService.flush();
    return createOndeaBackup();
  }

  Future<void> _done() async {
    await markOndeaBackupDone();
    _lastBackupChanged.value++;
  }

  Future<void> _export() => _run(_Task.export, () async {
    final strings = BibliothequeStrings.of(context);
    try {
      final bytes = await _backup();
      final saved = await FilePicker.saveFile(
        fileName: ondeaBackupFileName(DateTime.now()),
        bytes: bytes,
      );
      if (!mounted) return;
      if (saved == null) {
        showToast(context, strings.backupCancelled);
        return;
      }
      await _done();
      if (mounted) showToast(context, strings.backupSaved);
    } catch (e, stackTrace) {
      logger.log('Backup: export failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.backupFailed);
    }
  });

  Future<void> _share() => _run(_Task.share, () async {
    final strings = BibliothequeStrings.of(context);
    try {
      final bytes = await _backup();
      final name = ondeaBackupFileName(DateTime.now());
      final file = File('${(await getTemporaryDirectory()).path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      final result = await SharePlus.instance.share(
        ShareParams(
          subject: name,
          files: [XFile(file.path, mimeType: 'application/octet-stream')],
          fileNameOverrides: [name],
        ),
      );
      if (result.status == ShareResultStatus.success) await _done();
      if (result.status == ShareResultStatus.unavailable && mounted) {
        showToast(context, strings.backupFailed);
      }
    } catch (e, stackTrace) {
      logger.log('Backup: sharing failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.backupFailed);
    }
  });

  Future<void> _import() => _run(_Task.import, () async {
    final strings = BibliothequeStrings.of(context);
    final OndeaBackup backup;
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      backup = await _read(files);
    } on OndeaBackupException catch (e) {
      if (mounted) {
        showToast(
          context,
          e.error == OndeaBackupError.newer
              ? strings.restoreNewer
              : strings.restoreInvalid,
        );
      }
      return;
    } catch (e, stackTrace) {
      logger.log('Backup: reading failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.restoreInvalid);
      return;
    }
    if (!mounted || !await _confirmRestore(backup)) return;
    try {
      await listeningStatsService.flush();
      await restoreOndeaBackup(backup);
    } catch (e, stackTrace) {
      logger.log('Backup: restore failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.restoreFailed);
      return;
    }
    await _afterRestore(strings);
  });

  Future<void> _undo() => _run(_Task.undo, () async {
    final strings = BibliothequeStrings.of(context);
    final confirmed = await _confirm(
      title: strings.undoConfirmTitle,
      body: Text(strings.undoConfirmBody),
      action: strings.undo,
    );
    if (!confirmed) return;
    try {
      await undoOndeaRestore();
    } catch (e, stackTrace) {
      logger.log('Backup: undo failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.restoreFailed);
      return;
    }
    await _afterRestore(strings);
  });

  Future<void> _afterRestore(BibliothequeStrings strings) async {
    if (!mounted) return;
    await ondeaReloadAfterRestore(context);
    await _refreshUndo();
    if (mounted) showToast(context, strings.restoreDone);
  }

  /// One backup file (`.breeze` or `.ondea`), or Musify's `.hive` files
  /// (picked together).
  Future<OndeaBackup> _read(List<PlatformFile> files) async {
    var total = 0;
    final contents = <String, Uint8List>{};
    for (final file in files.take(4)) {
      total += await file.length() ?? 0;
      if (total > ondeaBackupMaxBytes) {
        throw const OndeaBackupException(OndeaBackupError.tooLarge);
      }
      contents[file.name] = await file.readAsBytes();
    }
    return readPickedOndeaBackup(contents);
  }

  Future<bool> _confirmRestore(OndeaBackup backup) {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final summary = backup.summary;
    final date = backup.createdAt;
    final lines = [
      (
        FluentIcons.apps_list_24_regular,
        strings.summaryPlaylists(summary.playlists),
      ),
      if (summary.folders > 0)
        (
          FluentIcons.folder_24_regular,
          strings.summaryFolders(summary.folders),
        ),
      (FluentIcons.star_24_regular, strings.summaryLiked(summary.likedSongs)),
      if (summary.localSongs > 0)
        (
          FluentIcons.phone_24_regular,
          strings.summaryLocal(summary.localSongs),
        ),
      if (summary.hasStats)
        (FluentIcons.data_bar_vertical_24_regular, strings.summaryStats),
      if (summary.hasSettings)
        (FluentIcons.settings_24_regular, strings.summarySettings),
    ];
    return _confirm(
      title: strings.restoreConfirmTitle,
      action: strings.restoreReplace,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            date == null
                ? strings.restoreConfirmBodyUndated
                : strings.restoreConfirmBody(_date(context, date)),
          ),
          const SizedBox(height: 16),
          Text(
            strings.backupContents,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          for (final (icon, text) in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<bool> _confirm({
    required String title,
    required Widget body,
    required String action,
  }) async {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final result = await showOndeaDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(FluentIcons.warning_24_regular, color: colorScheme.error),
        title: Text(title),
        content: SingleChildScrollView(child: body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final last = ondeaLastBackupAt();
    final stale = last == null || DateTime.now().difference(last) > _staleAfter;
    final undoSince = _undoSince;
    final idle = _busy == null;

    Widget? spinner(_Task task) => _busy == task
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : null;

    // Breeze 2.3: « Depuis l'ancienne app »: Breeze 2.2's steps, or
    // Ongaku's when only Ongaku is on the phone.
    final formerApp = _formerApp;
    final fromOngaku = formerApp == OndeaFormerApp.ongaku;
    final appId = AppIdStrings.of(context);
    final former = OngakuSettingsGroup(
      title: appId.section,
      tint: const Color(0xFFAF52DE),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fromOngaku ? appId.ongakuSteps : appId.breezeSteps,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: colorScheme.onSurface.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                appId.noDownloads,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
        if (formerApp != null)
          OngakuSettingsRow(
            title: appId.open,
            icon: FluentIcons.open_24_regular,
            onTap: () async {
              final opened = await ondeaOpenFormerApp(formerApp);
              if (!opened && context.mounted) {
                showToast(context, appId.notOpened);
              }
            },
          ),
        if (!breezeSettingHiddenOnTv('backupImport'))
          OngakuSettingsRow(
            title: fromOngaku ? appId.chooseFiles : appId.chooseFile,
            icon: FluentIcons.arrow_import_24_regular,
            description: fromOngaku
                ? appId.chooseFilesBody
                : appId.chooseFileBody,
            onTap: idle ? _import : null,
            trailing: spinner(_Task.import),
          ),
      ],
    );
    // Breeze 3.1.1: on a TV, only what it can open (file picker, share
    // sheet, folder: lib/ongaku/tv/tv_hidden_settings.dart).
    final canExport = !breezeSettingHiddenOnTv('backupExport');
    final canShare = !breezeSettingHiddenOnTv('backupShare');
    final canImport = !breezeSettingHiddenOnTv('backupImport');

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.backupTitle, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
            sliver: SliverList.list(
              children: [
                _Intro(strings: strings),
                const SizedBox(height: 22),
                if (widget.fromFormerApp) former,
                OngakuSettingsGroup(
                  title: strings.backupLast,
                  tint: stale
                      ? const Color(0xFFFF3B30)
                      : const Color(0xFF34C759),
                  children: [
                    OngakuSettingsRow(
                      title: last == null
                          ? strings.backupNever
                          : _date(context, last),
                      icon: last == null
                          ? FluentIcons.warning_24_regular
                          : FluentIcons.checkmark_circle_24_regular,
                      description: stale ? strings.backupOld : null,
                      trailing: const SizedBox.shrink(),
                    ),
                  ],
                ),
                if (canExport || canShare)
                  OngakuSettingsGroup(
                    title: strings.yourLibrary,
                    tint: const Color(0xFF007AFF),
                    children: [
                      if (canExport)
                        OngakuSettingsRow(
                          title: strings.backupExport,
                          icon: FluentIcons.save_24_regular,
                          onTap: idle ? _export : null,
                          trailing: spinner(_Task.export),
                        ),
                      if (canShare)
                        OngakuSettingsRow(
                          title: strings.backupShare,
                          icon: FluentIcons.share_24_regular,
                          onTap: idle ? _share : null,
                          trailing: spinner(_Task.share),
                        ),
                    ],
                  ),
                // Breeze 2.5: « Sauvegarde automatique ».
                if (!breezeSettingHiddenOnTv('autoBackup'))
                  BreezeAutoBackupSection(
                    onSaved: () {
                      _lastBackupChanged.value++;
                      setState(() {});
                      _refreshFound();
                    },
                  ),
                if (canImport || _found.isNotEmpty || undoSince != null)
                  OngakuSettingsGroup(
                    title: strings.restoreSection,
                    tint: const Color(0xFFFF9500),
                    children: [
                      if (canImport)
                        OngakuSettingsRow(
                          title: strings.backupImport,
                          icon: FluentIcons.folder_open_24_regular,
                          description: strings.backupImportBody,
                          onTap: idle ? _import : null,
                          trailing: spinner(_Task.import),
                        ),
                      if (_found.isNotEmpty)
                        OngakuSettingsRow(
                          key: const ValueKey('breeze-auto-found'),
                          title: SauvegardeStrings.of(context).found,
                          icon: FluentIcons.arrow_sync_24_regular,
                          description: SauvegardeStrings.of(context)
                              .foundBody(_found.length),
                          onTap: idle ? _importAuto : null,
                        ),
                      if (undoSince != null)
                        OngakuSettingsRow(
                          title: strings.restoreUndo,
                          icon: FluentIcons.arrow_counterclockwise_24_regular,
                          description: strings.restoreUndoBody(
                            _date(context, undoSince),
                          ),
                          onTap: idle ? _undo : null,
                          trailing: spinner(_Task.undo),
                        ),
                    ],
                  ),
                if (!widget.fromFormerApp) former,
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    strings.backupLegacy,
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ),
                if (!idle)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        strings.working,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.primary),
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
          const SliverMiniPlayerBottomSpace(),
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.strings});

  final BibliothequeStrings strings;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                FluentIcons.cloud_arrow_up_24_regular,
                size: 28,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.backupIntro,
                      style: const TextStyle(fontSize: 15, height: 1.35),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      strings.backupNotIncluded,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _date(BuildContext context, DateTime date) {
  final locale = Localizations.maybeLocaleOf(context)?.toString();
  try {
    return '${DateFormat.yMMMMd(locale).format(date)}, '
        '${DateFormat.Hm(locale).format(date)}';
  } catch (_) {
    return '${DateFormat.yMMMMd('en').format(date)}, '
        '${DateFormat.Hm('en').format(date)}';
  }
}

/// Puts the app back in step with the library it just read: Musify's
/// settings, likes, playlists, history, statistics and theme, then Ondéa's
/// local files, palette, calibrated sound and library layout, then the
/// features registered with [addOndeaRestoreListener].
Future<void> ondeaReloadAfterRestore(BuildContext context) async {
  void attempt(String what, void Function() reload) {
    try {
      reload();
    } catch (e, stackTrace) {
      logger.log(
        'Backup: reloading $what failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  attempt('settings', reloadSettingsFromStorage);
  attempt('songs', reloadSongLibraryStateFromStorage);
  attempt('playlists', reloadPlaylistLibraryStateFromStorage);
  attempt('search history', reloadSearchHistoryFromStorage);
  attempt('statistics', listeningStatsService.reload);
  attempt('local files', _reloadLocalLibrary);
  // A backup from before Ondéa Glass may hold `glass`: Ondéa Glass.
  attempt('palette', ongakuReloadPalette);
  attempt('sound', _reloadSound);
  attempt('library layout', ongakuReloadLibraryLayout);
  attempt('home layout', OndeaHomeLayout.reload);
  notifyOndeaRestoreListeners();

  try {
    await audioHandler.setShuffleMode(
      shuffleNotifier.value
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
    await audioHandler.setRepeatMode(repeatNotifier.value);
  } catch (e, stackTrace) {
    logger.log('Backup: player modes', error: e, stackTrace: stackTrace);
  }
  themeMode = getThemeMode(themeModeSetting);
  brightness = getBrightnessFromThemeMode(themeMode);
  // Breeze 3.1: the restored language is the app's choice (the system's
  // « Langue des applis » follows it).
  if (Hive.box('settings').get('languageCode') != null) {
    BreezeAppLanguage.pickedInApp(languageSetting.languageCode);
  }
  if (context.mounted) {
    await Musify.updateAppState(
      context,
      newThemeMode: themeMode,
      newLocale: languageSetting,
      newAccentColor: primaryColorSetting,
      useSystemColor: useSystemColor.value,
    );
    NavigationManager.refreshRouter();
  }
}

void _reloadLocalLibrary() {
  final user = Hive.box('user');
  final songs = user.get('ongakuLocalSongs', defaultValue: const []);
  final folders = user.get('ongakuLocalFolders', defaultValue: const []);
  localSongs.value = songs is List
      ? songs.whereType<Map>().map(Map.of).toList()
      : <Map>[];
  localMusicFolders.value = folders is List
      ? folders.map((e) => e.toString()).toList()
      : <String>[];
}

void _reloadSound() {
  final settings = Hive.box('settings');
  T read<T>(String key, T fallback) {
    final value = settings.get(key);
    return value is T ? value : fallback;
  }

  soundEnabled.value = read('ongakuSoundEnabled', true);
  soundLayer.value = SoundLayer.values.firstWhere(
    (l) => l.name == read('ongakuSoundLayer', 'none'),
    orElse: () => SoundLayer.none,
  );
  soundWidening.value = read('ongakuSoundWidening', 0);
  soundProfiles.value = {
    for (final e in read<Map>('ongakuSoundProfiles', const {}).entries)
      if (e.value is Map)
        e.key.toString(): SoundProfile.fromMap(e.value as Map),
  };
  crossfadeMode.value = CrossfadeMode.values.firstWhere(
    (m) => m.name == read('ongakuCrossfadeMode', 'off'),
    orElse: () => CrossfadeMode.off,
  );
  crossfadeSeconds.value = read<num>('ongakuCrossfadeSeconds', 6).toDouble();
}
