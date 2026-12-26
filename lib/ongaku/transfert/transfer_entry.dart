/*
 *     Ondéa — an Apple Music style edition of Musify.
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
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_page.dart';
import 'package:musify/ongaku/transfert/transfer_progress.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/platform_utils.dart';

export 'package:musify/ongaku/transfert/transfer_progress.dart'
    show OndeaTransferHost, ondeaTransferPath;

/// Routes to add under the settings route: `/settings/transfer`.
List<GoRoute> ondeaTransferRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'transfer',
    pageBuilder: (context, state) => pushPage(
      child: OndeaTransferPage(
        importCopied: state.uri.queryParameters['view'] != 'imports',
      ),
      state: state,
    ),
  ),
];

/// Search words of the settings row (for `OndeaSettingsItem.terms`).
List<String> ondeaTransferSettingsTerms(BuildContext context) {
  final s = TransfertStrings.of(context);
  return [
    s.title,
    s.entryDescription,
    'transfert',
    'transfer',
    'import',
    'playlist',
    for (final app in musicApps) app.name,
  ];
}

/// The « Importer une playlist » row, for the Sources section of the
/// settings. Names the music apps found on the phone.
Widget ondeaTransferSettingsEntry(BuildContext context) =>
    const _TransferEntry();

class _TransferEntry extends StatefulWidget {
  const _TransferEntry();

  @override
  State<_TransferEntry> createState() => _TransferEntryState();
}

class _TransferEntryState extends State<_TransferEntry> {
  final _transfer = OndeaTransfer.instance;

  @override
  void initState() {
    super.initState();
    if (_transfer.installedApps.value == null && isAndroidPlatform) {
      unawaited(_transfer.refreshApps());
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    return ValueListenableBuilder<List<MusicApp>?>(
      valueListenable: _transfer.installedApps,
      builder: (context, apps, _) => OngakuSettingsRow(
        title: s.title,
        icon: FluentIcons.arrow_download_24_regular,
        description: apps == null || apps.isEmpty
            ? s.entryDescription
            : s.detected([for (final app in apps) app.name]),
        onTap: () => context.push(ondeaTransferPath),
      ),
    );
  }
}

/// « Importez vos playlists Spotify », for the Library or
/// Home. Shows only on Android, when a music app is found, nothing was
/// transferred yet and the card was not closed; takes no space otherwise.
class OndeaTransferCard extends StatefulWidget {
  const OndeaTransferCard({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 16),
    this.transfer,
  });

  /// Around the card (nothing when it is hidden).
  final EdgeInsets padding;

  /// The transfer to show (tests); [OndeaTransfer.instance] by default.
  final OndeaTransfer? transfer;

  @override
  State<OndeaTransferCard> createState() => _OndeaTransferCardState();
}

class _OndeaTransferCardState extends State<OndeaTransferCard> {
  late final OndeaTransfer _transfer =
      widget.transfer ?? OndeaTransfer.instance;
  late final Listenable _changes = Listenable.merge([
    _transfer.installedApps,
    _transfer.promoHidden,
    _transfer.queue,
  ]);

  @override
  void initState() {
    super.initState();
    if (_transfer.installedApps.value == null &&
        !_transfer.promoHidden.value &&
        _transfer.detector.supported) {
      unawaited(_transfer.refreshApps());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final apps = _transfer.installedApps.value ?? const [];
        final show =
            apps.isNotEmpty &&
            !_transfer.promoHidden.value &&
            _transfer.nothingImported;
        return AnimatedSize(
          duration: OngakuMotion.medium,
          curve: OngakuMotion.curve,
          alignment: Alignment.topCenter,
          child: show
              ? Padding(
                  padding: widget.padding,
                  child: _PromoCard(
                    apps: apps,
                    onOpen: () => context.push(ondeaTransferPath),
                    onHide: () => unawaited(_transfer.hidePromo()),
                  ),
                )
              : const SizedBox(width: double.infinity),
        );
      },
    );
  }
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({
    required this.apps,
    required this.onOpen,
    required this.onHide,
  });

  final List<MusicApp> apps;
  final VoidCallback onOpen;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final s = TransfertStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final names = [for (final app in apps) app.name];
    final accent = serviceColor(apps.first.service);
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(20),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                accent.withValues(alpha: 0.16),
                colorScheme.surfaceContainerLow,
              ),
              colorScheme.surfaceContainerLow,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LogoStack(apps: apps),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.promoTitle(names),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.promoBody,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: onOpen,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        shape: RoundedSuperellipseBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(s.promoAction),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onHide,
                tooltip: s.hide,
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: colorScheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Up to three app logos, overlapping.
class _LogoStack extends StatelessWidget {
  const _LogoStack({required this.apps});

  final List<MusicApp> apps;

  @override
  Widget build(BuildContext context) {
    const size = 40.0;
    const step = 14.0;
    final shown = apps.take(3).toList();
    return SizedBox(
      width: size + step * (shown.length - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = shown.length - 1; i >= 0; i--)
            Positioned(
              left: step * i,
              child: ServiceLogo(shown[i].service, size: size),
            ),
        ],
      ),
    );
  }
}
