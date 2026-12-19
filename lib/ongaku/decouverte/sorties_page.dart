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

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Path of the « Sorties » page under Home.
const breezeSortiesPath = '/home/sorties';

/// Opens [release] (Musify's album page) and takes its dot away.
void breezeOpenSortie(BuildContext context, SortieRelease release) {
  unawaited(BreezeSorties.markOpened(release.id));
  context.push(
    NavigationManager.albumPath(context, release.id),
    extra: release.toAlbumMap(),
  );
}

String _subtitle(SortieRelease release) => [
  release.artist,
  release.type,
  release.year?.toString(),
].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

/// « Sorties »: the new releases of the followed artists, newest first,
/// a dot on those not opened yet.
class BreezeSortiesPage extends StatelessWidget {
  const BreezeSortiesPage({super.key});

  Future<void> _check(BuildContext context) async {
    final strings = DecouverteStrings.of(context);
    final found = await BreezeSorties.check(force: true);
    if (!context.mounted) return;
    showToast(
      context,
      found == null
          ? strings.sortiesOffline
          : found == 0
          ? strings.sortiesNone
          : strings.sortiesFound(found),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = DecouverteStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ValueListenableBuilder<SortiesState>(
        valueListenable: BreezeSorties.state,
        builder: (context, state, _) {
          final releases = state.releases;
          return CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: strings.sorties,
                  showBack: true,
                  trailing: ValueListenableBuilder<bool>(
                    valueListenable: BreezeSorties.checking,
                    builder: (context, checking, _) => checking
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            key: const ValueKey('breeze-sorties-check'),
                            tooltip: strings.sortiesCheck,
                            onPressed: () => _check(context),
                            icon: Icon(
                              Icons.refresh_rounded,
                              color: colorScheme.primary,
                            ),
                          ),
                  ),
                ),
              ),
              if (state.unopened > 0)
                SliverToBoxAdapter(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: EdgeInsets.only(right: margin - 8, top: 4),
                      child: TextButton(
                        onPressed: () =>
                            unawaited(BreezeSorties.markAllOpened()),
                        child: Text(strings.sortiesAllRead),
                      ),
                    ),
                  ),
                ),
              if (releases.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.all(margin),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.new_releases_outlined,
                          size: 48,
                          color: colorScheme.onSurface.withValues(alpha: 0.35),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          strings.sortiesEmpty,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          strings.sortiesEmptyHint,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: releases.length,
                  itemBuilder: (context, index) =>
                      _SortieRow(release: releases[index]),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
              const OndeaBottomInset(),
            ],
          );
        },
      ),
    );
  }
}

class _SortieRow extends StatelessWidget {
  const _SortieRow({required this.release});

  final SortieRelease release;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = DecouverteStrings.of(context);
    final margin = ongakuPageMargin(context);
    return InkWell(
      key: ValueKey('breeze-sortie-${release.id}'),
      onTap: () => breezeOpenSortie(context, release),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 12,
              child: release.opened
                  ? null
                  : Semantics(
                      label: strings.sortiesNew,
                      child: Container(
                        key: const ValueKey('breeze-sortie-dot'),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 4),
            SizedBox.square(
              dimension: 60,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(8),
                child: OngakuCoverImage(release.image),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    release.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 16,
                      fontWeight: release.opened
                          ? FontWeight.w500
                          : FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _subtitle(release),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurface.withValues(alpha: 0.6),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: colorScheme.onSurface.withValues(alpha: 0.35),
            ),
          ],
        ),
      ),
    );
  }
}

/// Words the settings search finds « Notifier les sorties » by.
List<String> breezeSortiesSettingsTerms(BuildContext context) {
  final strings = DecouverteStrings.of(context);
  return [
    strings.notifyTitle,
    strings.notifyDescription,
    ...strings.sortiesTerms,
  ];
}

/// Settings row « Notifier les sorties ».
Widget breezeSortiesSettingsEntry(BuildContext context) {
  final strings = DecouverteStrings.of(context);
  Future<void> set(bool on) async {
    final ok = await BreezeSorties.setNotify(on);
    if (!ok && context.mounted) showToast(context, strings.notifyDenied);
  }

  return ValueListenableBuilder<bool>(
    valueListenable: breezeNotifySorties,
    builder: (context, on, _) => OngakuSettingsRow(
      title: strings.notifyTitle,
      description: strings.notifyDescription,
      icon: Icons.notifications_active_outlined,
      onTap: () => unawaited(set(!on)),
      trailing: Switch(value: on, onChanged: (value) => unawaited(set(value))),
    ),
  );
}
