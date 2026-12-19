/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1 « Synchro »: one entry of Paramètres for the two ways the
/// library goes from one device to another. Musify's « Synchro en réseau
/// local » (Wi-Fi, `LocalSyncPage`, `/settings/local-sync`) and Breeze's
/// « Synchro entre appareils » (a cloud folder, `BreezeSynchroPage`,
/// `/settings/synchro`) keep their pages and links; this page only says
/// when to use which, and how each one stands.
library;

import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/l10n/accueil_strings.dart';
import 'package:musify/ongaku/l10n/synchro_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_section.dart'
    show breezeBackupDate;
import 'package:musify/ongaku/synchro/synchro_page.dart' show breezeSynchroPath;
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/ongaku/tv/tv_hidden_settings.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/local_sync_service.dart';
import 'package:musify/services/settings_manager.dart'
    show localSyncEnabled, localSyncLastSyncedAt;
import 'package:musify/utilities/platform_utils.dart' show isAndroidPlatform;
import 'package:musify/widgets/mini_player_bottom_space.dart';

const breezeSyncPath = '/settings/sync';

/// Musify's Wi-Fi synchro page.
const breezeLocalSyncPath = '/settings/local-sync';

const _tint = Color(0xFF0A84FF);

/// Which ways this device offers (tests set them).
@visibleForTesting
bool Function() breezeSyncWifiSupported = () =>
    LocalSyncService.instance.isSupportedPlatform;
@visibleForTesting
bool Function() breezeSyncCloudSupported = () => isAndroidPlatform;

/// Whether the « Synchro » row shows at all.
bool breezeSyncAvailable() => breezeSyncWifiSupported() || _cloudSupported();

/// Breeze 3.1.1: the cloud folder needs Android's folder picker, which
/// many TVs lack (lib/ongaku/tv/tv_hidden_settings.dart).
bool _cloudSupported() =>
    breezeSyncCloudSupported() && !breezeSettingHiddenOnTv('syncCloud');

List<GoRoute> breezeSyncRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'sync',
    pageBuilder: (context, state) =>
        pushPage(child: const BreezeSyncPage(), state: state),
  ),
];

/// Words the settings search finds « Synchro » by: both ways' names and
/// words, so « Wi-Fi », « réseau local », « Drive » or « cloud » find it.
List<String> breezeSyncSettingsTerms(BuildContext context) {
  final s = AccueilStrings.of(context);
  final l10n = context.l10n!;
  final cloud = SynchroStrings.of(context);
  return [
    s.sync,
    s.wifi,
    s.cloud,
    l10n.syncTitle,
    l10n.syncOverNetwork,
    l10n.syncOffDescription,
    'sync',
    'wi-fi',
    cloud.title,
    cloud.description,
    ...cloud.terms,
  ];
}

Widget breezeSyncSettingsEntry(BuildContext context) => const _SyncRow();

String _profileId() => BreezeProfils.current?.id ?? BreezeProfil.mainId;

bool _cloudOn() {
  final c = BreezeSynchro.config.value;
  return c.enabled && c.tree != null;
}

Listenable _syncState() => Listenable.merge([
  localSyncEnabled,
  localSyncLastSyncedAt,
  BreezeSynchro.config,
  BreezeProfils.registry,
]);

/// The row of Paramètres: which ways are on.
class _SyncRow extends StatelessWidget {
  const _SyncRow();

  @override
  Widget build(BuildContext context) {
    final s = AccueilStrings.of(context);
    unawaited(BreezeSynchro.load());
    return ListenableBuilder(
      listenable: _syncState(),
      builder: (context, _) {
        final ways = [
          if (breezeSyncWifiSupported() && localSyncEnabled.value) s.wifiShort,
          if (_cloudSupported() && _cloudOn()) s.cloudShort,
        ];
        return OngakuSettingsRow(
          key: const ValueKey('breeze-sync-row'),
          title: s.sync,
          icon: FluentIcons.arrow_sync_24_regular,
          description: ways.isEmpty ? s.syncOff : s.syncOn(ways),
          onTap: () => context.push(breezeSyncPath),
        );
      },
    );
  }
}

/// « Synchro »: the two ways, each with when to use it and how it stands.
class BreezeSyncPage extends StatefulWidget {
  const BreezeSyncPage({super.key});

  @override
  State<BreezeSyncPage> createState() => _BreezeSyncPageState();
}

class _BreezeSyncPageState extends State<BreezeSyncPage> {
  @override
  void initState() {
    super.initState();
    unawaited(BreezeSynchro.load());
  }

  String _state(AccueilStrings s, bool on, DateTime? last) {
    if (!on) return s.off;
    if (last == null) return s.on;
    return '${s.on} · ${s.last(breezeBackupDate(context, last))}';
  }

  @override
  Widget build(BuildContext context) {
    final s = AccueilStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: _syncState(),
        builder: (context, _) {
          final cloudLast = BreezeSynchro.config.value
              .statusOf(_profileId())
              .lastAt;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(title: s.sync, showBack: true),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 8, margin, 24),
                sliver: SliverList.list(
                  children: [
                    OngakuSettingsGroup(
                      title: '',
                      tint: _tint,
                      children: [
                        if (breezeSyncWifiSupported())
                          OngakuSettingsRow(
                            key: const ValueKey('breeze-sync-wifi'),
                            title: s.wifi,
                            icon: FluentIcons.wifi_1_24_regular,
                            description:
                                '${s.wifiWhen}\n'
                                '${_state(s, localSyncEnabled.value, localSyncLastSyncedAt.value)}',
                            onTap: () => context.push(breezeLocalSyncPath),
                          ),
                        if (_cloudSupported())
                          OngakuSettingsRow(
                            key: const ValueKey('breeze-sync-cloud'),
                            title: s.cloud,
                            icon: FluentIcons.cloud_sync_24_regular,
                            description:
                                '${s.cloudWhen}\n'
                                '${_state(s, _cloudOn(), cloudLast)}',
                            onTap: () => context.push(breezeSynchroPath),
                          ),
                      ],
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
