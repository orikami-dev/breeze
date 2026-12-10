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

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/harmonie/glass_menu.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/sauvegarde_strings.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_logic.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_service.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;

/// Whether the section shows (Android: folders of the Storage Access
/// Framework). Tests and captures turn it on.
bool Function() breezeAutoBackupAvailable = () => isAndroidPlatform;

/// Opens the system folder picker; the tree URI, kept with a lasting
/// read and write access, or null. Tests replace it.
Future<String?> Function() breezePickBackupFolder = _pickFolder;

Future<String?> _pickFolder() async {
  final uri = await FilePicker.pickDirectory(
    androidOptions: const FilePickerAndroidOptions(
      safOptions: AndroidSAFOptions(
        grant: AndroidSAFGrant.lifetime,
        accessMode: AndroidSAFAccessMode.readWrite,
      ),
    ),
  );
  if (uri == null) return null;
  return uri.scheme == 'content' ? uri.toString() : null;
}

/// « Sauvegarde automatique », in the « Sauvegarde et restauration » page:
/// switch, folder, frequency, how many to keep, the last one, « Sauvegarder
/// maintenant », and a quiet notice when the folder cannot be reached.
class BreezeAutoBackupSection extends StatefulWidget {
  const BreezeAutoBackupSection({super.key, this.onSaved});

  /// A backup was just made (the page shows the new date).
  final VoidCallback? onSaved;

  @override
  State<BreezeAutoBackupSection> createState() =>
      _BreezeAutoBackupSectionState();
}

class _BreezeAutoBackupSectionState extends State<BreezeAutoBackupSection> {
  @override
  void initState() {
    super.initState();
    unawaited(BreezeAutoBackup.refreshState().catchError((Object _) {}));
  }

  Future<bool> _pick() async {
    final strings = SauvegardeStrings.of(context);
    try {
      final tree = await breezePickBackupFolder();
      if (tree == null) return false;
      await BreezeAutoBackup.setFolder(tree);
      return true;
    } catch (e) {
      logger.log('Auto backup: folder not picked', error: e);
      if (mounted) showToast(context, strings.notSupported);
      return false;
    }
  }

  Future<void> _toggle(bool on) async {
    if (on && BreezeAutoBackup.config.value.tree == null) {
      // The folder comes first; cancelled, the switch stays off.
      if (!await _pick()) return;
      unawaited(_now(quiet: true));
      return;
    }
    await BreezeAutoBackup.setEnabled(on);
    if (on) unawaited(BreezeAutoBackup.maybeRun().then((_) => _saved()));
  }

  void _saved() {
    if (mounted) widget.onSaved?.call();
  }

  Future<void> _now({bool quiet = false}) async {
    final strings = SauvegardeStrings.of(context);
    final result = await BreezeAutoBackup.run();
    if (!mounted) return;
    if (result == AutoBackupResult.done) _saved();
    if (quiet && result == AutoBackupResult.done) return;
    switch (result) {
      case AutoBackupResult.done:
        showToast(context, strings.done);
      case AutoBackupResult.failed:
        showToast(context, strings.failed);
      default:
        break;
    }
  }

  Future<void> _chooseFrequency(BuildContext anchor) async {
    final strings = SauvegardeStrings.of(context);
    final current = BreezeAutoBackup.config.value.frequency;
    final picked = await showOndeaGlassMenu<AutoBackupFrequency>(
      anchor,
      items: [
        for (final f in AutoBackupFrequency.values)
          _choice(f, strings.frequencyLabel(f), selected: f == current),
      ],
    );
    if (picked != null) await BreezeAutoBackup.setFrequency(picked);
  }

  Future<void> _chooseKeep(BuildContext anchor) async {
    final strings = SauvegardeStrings.of(context);
    final current = BreezeAutoBackup.config.value.keep;
    final picked = await showOndeaGlassMenu<int>(
      anchor,
      items: [
        for (final n in autoBackupKeepChoices)
          _choice(n, strings.keepLabel(n), selected: n == current),
      ],
    );
    if (picked != null) await BreezeAutoBackup.setKeep(picked);
  }

  PopupMenuItem<T> _choice<T>(
    T value,
    String label, {
    required bool selected,
  }) => PopupMenuItem<T>(
    value: value,
    child: Row(
      children: [
        Expanded(child: Text(label)),
        if (selected)
          Icon(
            Icons.check_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (!breezeAutoBackupAvailable()) return const SizedBox.shrink();
    final strings = SauvegardeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<AutoBackupConfig>(
      valueListenable: BreezeAutoBackup.config,
      builder: (context, c, _) {
        final hasFolder = c.tree != null;
        final last = c.lastAt;
        return OngakuSettingsGroup(
          title: strings.section,
          tint: const Color(0xFF30B0C7),
          children: [
            if (c.enabled && c.unreachable)
              OngakuSettingsRow(
                key: const ValueKey('breeze-auto-unreachable'),
                title: strings.unreachable,
                icon: FluentIcons.folder_prohibited_24_regular,
                iconColor: const Color(0xFFFF9500),
                description: strings.unreachableBody,
                onTap: _pick,
                trailing: Text(
                  strings.chooseAgain,
                  style: TextStyle(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            OngakuSettingsRow(
              key: const ValueKey('breeze-auto-switch'),
              title: strings.automatic,
              icon: FluentIcons.arrow_sync_24_regular,
              description: strings.automaticBody(c.frequency),
              onTap: () => _toggle(!c.enabled),
              trailing: Switch(value: c.enabled, onChanged: _toggle),
            ),
            if (hasFolder) ...[
              OngakuSettingsRow(
                title: strings.folder,
                icon: FluentIcons.folder_24_regular,
                description: c.folderLabel ?? strings.chooseFolder,
                onTap: _pick,
              ),
              Builder(
                builder: (anchor) => OngakuSettingsRow(
                  title: strings.frequency,
                  icon: FluentIcons.calendar_24_regular,
                  description: strings.frequencyLabel(c.frequency),
                  onTap: () => _chooseFrequency(anchor),
                ),
              ),
              Builder(
                builder: (anchor) => OngakuSettingsRow(
                  title: strings.keep,
                  icon: FluentIcons.stack_24_regular,
                  description: strings.keepLabel(c.keep),
                  onTap: () => _chooseKeep(anchor),
                ),
              ),
              OngakuSettingsRow(
                title: strings.last,
                icon: FluentIcons.history_24_regular,
                description: last == null
                    ? strings.lastNever
                    : strings.lastLine(
                        breezeBackupDate(context, last),
                        c.lastSize ?? 0,
                      ),
                trailing: const SizedBox.shrink(),
              ),
              ValueListenableBuilder<bool>(
                valueListenable: BreezeAutoBackup.running,
                builder: (context, running, _) => OngakuSettingsRow(
                  key: const ValueKey('breeze-auto-now'),
                  title: strings.now,
                  icon: FluentIcons.arrow_upload_24_regular,
                  onTap: running ? null : _now,
                  trailing: running
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A date and time for the page, in the app's language.
String breezeBackupDate(BuildContext context, DateTime date) {
  final locale = Localizations.maybeLocaleOf(context)?.toString();
  try {
    return '${DateFormat.yMMMd(locale).format(date)}, '
        '${DateFormat.Hm(locale).format(date)}';
  } catch (_) {
    return '${DateFormat.yMMMd('en').format(date)}, '
        '${DateFormat.Hm('en').format(date)}';
  }
}

/// The automatic backups found in the folder, to pick one to restore.
/// Completes with its name, or null.
Future<String?> showBreezeAutoBackupPicker(
  BuildContext context,
  List<BackupFolderEntry> found,
) {
  final strings = SauvegardeStrings.of(context);
  return showOndeaGlassSheet<String>(
    context,
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(strings.foundTitle),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(strings.noneFound),
          ),
        for (final entry in found)
          ListTile(
            leading: const Icon(FluentIcons.document_24_regular),
            title: Text(breezeBackupDate(sheet, autoBackupDateOf(entry.name)!)),
            subtitle: Text(strings.sizeLabel(entry.size)),
            onTap: () => Navigator.of(sheet).pop(entry.name),
          ),
      ],
    ),
  );
}
