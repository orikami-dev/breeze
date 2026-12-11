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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/synchro_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_section.dart'
    show breezeBackupDate, breezePickBackupFolder;
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Breeze 3.0 « Synchro entre appareils »: Paramètres > Stockage >
/// Synchro entre appareils.

const breezeSynchroPath = '/settings/synchro';
const _tint = Color(0xFF0A84FF);

List<GoRoute> breezeSynchroRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'synchro',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeSynchroPage(), state: state),
  ),
];

/// Words the settings search finds the row by.
List<String> breezeSynchroSettingsTerms(BuildContext context) {
  final strings = SynchroStrings.of(context);
  return [strings.title, strings.description, ...strings.terms];
}

/// The settings row: the last synchro, or what it is for.
Widget breezeSynchroSettingsEntry(BuildContext context) =>
    const _SynchroSettingsRow();

class _SynchroSettingsRow extends StatelessWidget {
  const _SynchroSettingsRow();

  @override
  Widget build(BuildContext context) {
    final strings = SynchroStrings.of(context);
    unawaited(BreezeSynchro.load());
    return ListenableBuilder(
      listenable: Listenable.merge([
        BreezeSynchro.config,
        BreezeProfils.registry,
      ]),
      builder: (context, _) {
        final c = BreezeSynchro.config.value;
        final last = c.statusOf(_profileId()).lastAt;
        return OngakuSettingsRow(
          key: const ValueKey('breeze-synchro-row'),
          title: strings.title,
          icon: FluentIcons.cloud_sync_24_regular,
          description: c.enabled && c.tree != null
              ? strings.lastLine(
                  last == null
                      ? strings.never
                      : breezeBackupDate(context, last),
                )
              : strings.description,
          onTap: () => context.push(breezeSynchroPath),
        );
      },
    );
  }
}

String _profileId() => BreezeProfils.current?.id ?? BreezeProfil.mainId;

class BreezeSynchroPage extends StatefulWidget {
  const BreezeSynchroPage({super.key});

  @override
  State<BreezeSynchroPage> createState() => _BreezeSynchroPageState();
}

class _BreezeSynchroPageState extends State<BreezeSynchroPage> {
  @override
  void initState() {
    super.initState();
    unawaited(BreezeSynchro.load());
  }

  /// One sentence first, then the system's folder picker.
  Future<bool> _pick() async {
    final strings = SynchroStrings.of(context);
    final go = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          FluentIcons.folder_24_regular,
          color: Theme.of(dialogContext).colorScheme.primary,
        ),
        title: Text(strings.pickTitle),
        content: Text(strings.pickBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const ValueKey('breeze-synchro-pick-go'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.pickGo),
          ),
        ],
      ),
    );
    if (go != true) return false;
    try {
      final tree = await breezePickBackupFolder();
      if (tree == null) return false;
      await BreezeSynchro.setFolder(tree);
      return true;
    } catch (e) {
      logger.log('Synchro: folder not picked', error: e);
      if (mounted) showToast(context, strings.failed);
      return false;
    }
  }

  Future<void> _toggle(bool on) async {
    if (on && BreezeSynchro.config.value.tree == null) {
      await _pick();
      return;
    }
    await BreezeSynchro.setEnabled(on);
  }

  Future<void> _now() async {
    final strings = SynchroStrings.of(context);
    final result = await BreezeSynchro.run();
    if (!mounted) return;
    switch (result) {
      case SynchroResult.done:
        showToast(context, strings.done);
      case SynchroResult.unreachable:
        showToast(context, strings.unreachable);
      case SynchroResult.failed:
        showToast(context, strings.failed);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = SynchroStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final note = TextStyle(
      fontSize: 13.5,
      height: 1.35,
      color: colorScheme.onSurface.withValues(alpha: 0.62),
    );
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          BreezeSynchro.config,
          BreezeProfils.registry,
        ]),
        builder: (context, _) {
          final c = BreezeSynchro.config.value;
          final registry = BreezeProfils.registry.value;
          final profil = registry?.current;
          final status = c.statusOf(_profileId());
          final on = c.enabled && c.tree != null;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: strings.pageTitle,
                  showBack: true,
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
                sliver: SliverList.list(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                      child: Text(
                        strings.intro,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.35,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                      child: Text(strings.how, style: note),
                    ),
                    OngakuSettingsGroup(
                      title: '',
                      tint: _tint,
                      children: [
                        if (on && c.unreachable)
                          OngakuSettingsRow(
                            key: const ValueKey('breeze-synchro-unreachable'),
                            title: strings.unreachable,
                            icon: FluentIcons.folder_prohibited_24_regular,
                            iconColor: const Color(0xFFFF9500),
                            onTap: _pick,
                          ),
                        OngakuSettingsRow(
                          key: const ValueKey('breeze-synchro-switch'),
                          title: strings.enable,
                          icon: FluentIcons.cloud_sync_24_regular,
                          description: profil == null
                              ? null
                              : strings.profileNote(profil.name),
                          onTap: isAndroidPlatform ? () => _toggle(!on) : null,
                          trailing: Switch(
                            value: on,
                            onChanged: isAndroidPlatform ? _toggle : null,
                          ),
                        ),
                        if (c.tree != null)
                          OngakuSettingsRow(
                            key: const ValueKey('breeze-synchro-folder'),
                            title: strings.folder,
                            icon: FluentIcons.folder_24_regular,
                            description: c.label ?? strings.changeFolder,
                            onTap: _pick,
                          ),
                        if (on) ...[
                          OngakuSettingsRow(
                            title: strings.last,
                            icon: FluentIcons.history_24_regular,
                            description: status.lastAt == null
                                ? strings.never
                                : breezeBackupDate(context, status.lastAt!),
                            trailing: const SizedBox.shrink(),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: BreezeSynchro.running,
                            builder: (context, running, _) => OngakuSettingsRow(
                              key: const ValueKey('breeze-synchro-now'),
                              title: running ? strings.running : strings.now,
                              icon: FluentIcons.arrow_sync_24_regular,
                              onTap: running ? null : _now,
                              trailing: running
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (on) ...[
                      const SizedBox(height: 18),
                      OngakuSettingsGroup(
                        title: strings.devices,
                        tint: _tint,
                        children: [
                          if (status.devices.isEmpty)
                            OngakuSettingsRow(
                              title: strings.noDevice,
                              icon: FluentIcons.phone_laptop_24_regular,
                              trailing: const SizedBox.shrink(),
                            ),
                          for (final device in status.devices)
                            OngakuSettingsRow(
                              title: strings.deviceLine(device.shortName),
                              icon: FluentIcons.phone_laptop_24_regular,
                              description: breezeBackupDate(
                                context,
                                device.writtenAt,
                              ),
                              trailing: const SizedBox.shrink(),
                            ),
                        ],
                      ),
                      if (status.merged > 0 || status.ignored > 0)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                          child: Text(
                            [
                              if (status.merged > 0)
                                strings.received(status.merged),
                              if (status.ignored > 0)
                                strings.ignored(status.ignored),
                            ].join(' '),
                            style: note,
                          ),
                        ),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 14, 4, 24),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            FluentIcons.info_24_regular,
                            size: 18,
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.55,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(strings.limit, style: note)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}
