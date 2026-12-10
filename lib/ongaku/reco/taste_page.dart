/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/filtres/hidden_page.dart' show ondeaHiddenPath;
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/l10n/reglages_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_store.dart';
import 'package:musify/ongaku/stats/lastfm_import_page.dart'
    show OndeaLastFmImportRow;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/settings_manager.dart' show wrappedEnabled;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of the "Tes goûts" page, under the settings.
const ondeaTastePath = '/settings/taste';

/// Settings > Tes goûts ([ondeaTastePath]). Goes in the settings branch's
/// routes, next to the other `/settings/...` pages.
List<GoRoute> ondeaRecoRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'taste',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaTastePage(), state: state),
  ),
];

/// The row of Réglages > Lecture that opens "Tes goûts".
Widget ondeaTasteSettingsEntry(BuildContext context) =>
    const _TasteSettingsEntry();

/// Words the settings search finds the row by.
List<String> ondeaTasteSettingsTerms(BuildContext context) {
  final strings = RecoStrings.of(context);
  return [
    strings.tasteTitle,
    strings.entryDescription,
    strings.personalize,
    strings.reset,
    strings.discoveries,
    'recommandations',
    'recommendations',
    'goûts',
    'taste',
    'mix',
  ];
}

class _TasteSettingsEntry extends StatelessWidget {
  const _TasteSettingsEntry();

  @override
  Widget build(BuildContext context) {
    final strings = RecoStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: recoPersonalize,
      builder: (context, on, _) => OngakuSettingsRow(
        title: strings.tasteTitle,
        icon: Icons.auto_awesome_rounded,
        description: on ? strings.entryDescription : strings.personalOff,
        onTap: () => context.push(ondeaTastePath),
      ),
    );
  }
}

/// "Tes goûts": the personalisation switch, the favourite artists the
/// profile found (and when they are heard), the familiar / discovery
/// balance of the mixes, what was set aside, and a reset.
class OndeaTastePage extends StatelessWidget {
  const OndeaTastePage({super.key});

  static const _tint = Color(0xFFAF52DE);

  @override
  Widget build(BuildContext context) {
    final strings = RecoStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([OndeaReco.changes, wrappedEnabled]),
        builder: (context, _) {
          final personal = recoPersonalize.value;
          final statsOn = OndeaReco.statsEnabled();
          final profile = OndeaReco.profile();
          final store = OndeaReco.store;
          return CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: strings.tasteTitle,
                  showBack: true,
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
                sliver: SliverList.list(
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _personalGroup(context, strings, personal, statsOn),
                            _favoritesGroup(
                              context,
                              strings,
                              personal,
                              profile,
                            ),
                            if (personal) _balanceGroup(context, strings),
                            _hiddenGroup(context, strings, store),
                            _resetGroup(context, strings),
                            const MiniPlayerBottomSpace(),
                            const SizedBox(height: 24),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _personalGroup(
    BuildContext context,
    RecoStrings strings,
    bool personal,
    bool statsOn,
  ) {
    final count = OndeaReco.store.events.length;
    return OngakuSettingsGroup(
      title: strings.groupPersonal,
      tint: _tint,
      children: [
        OngakuSettingsRow(
          title: strings.personalize,
          icon: Icons.auto_awesome_rounded,
          description: strings.personalizeDesc,
          trailing: Switch(
            key: const ValueKey('ondea-personalize'),
            value: personal,
            onChanged: (value) => recoPersonalize.value = value,
          ),
          onTap: () => recoPersonalize.value = !personal,
        ),
        if (personal && !statsOn)
          OngakuSettingsRow(
            title: strings.statsOff,
            icon: Icons.bar_chart_rounded,
            iconColor: const Color(0xFFFF9500),
          ),
        OngakuSettingsRow(
          title: strings.privacy,
          icon: Icons.lock_rounded,
          iconColor: const Color(0xFF34C759),
          description: count > 0 ? strings.signals(count) : null,
        ),
        // Breeze 2.3: « Importer depuis Last.fm ».
        if (personal) const OndeaLastFmImportRow(),
      ],
    );
  }

  Widget _favoritesGroup(
    BuildContext context,
    RecoStrings strings,
    bool personal,
    TasteProfile profile,
  ) {
    final favorites = personal
        ? profile.favoriteArtists(limit: 10)
        : const <FavoriteArtist>[];
    final best = favorites.isEmpty ? 1.0 : favorites.first.score;
    return OngakuSettingsGroup(
      title: strings.groupFavorites,
      tint: _tint,
      children: [
        if (!personal)
          OngakuSettingsRow(
            title: strings.personalOff,
            icon: Icons.pause_circle_outline_rounded,
          )
        else if (favorites.isEmpty)
          OngakuSettingsRow(
            title: strings.noFavorites,
            icon: Icons.music_note_rounded,
          )
        else
          for (final (index, artist) in favorites.indexed)
            _ArtistRow(
              key: ValueKey('ondea-favorite-${artist.key}'),
              rank: index + 1,
              artist: artist,
              share: (artist.score / best).clamp(0.05, 1.0),
              when: strings.heardWhen(
                part: artist.part,
                weekend: artist.weekend,
              ),
              blockLabel: strings.noMore,
              onBlock: () {
                OndeaReco.blockArtist(artist.name);
                showToastWithButton(
                  context,
                  strings.artistBlocked(artist.name),
                  strings.undo,
                  () => OndeaReco.unblockArtist(artist.key),
                );
              },
            ),
      ],
    );
  }

  Widget _balanceGroup(BuildContext context, RecoStrings strings) {
    return OngakuSettingsGroup(
      title: strings.groupBalance,
      tint: _tint,
      children: [const _BalanceRow()],
    );
  }

  Widget _hiddenGroup(
    BuildContext context,
    RecoStrings strings,
    TasteStore store,
  ) {
    final blocked = store.blockedArtists.entries.toList().reversed.toList();
    final less = store.lessLiked.values.toList().reversed.take(50).toList();
    final colorScheme = Theme.of(context).colorScheme;
    Widget restore(VoidCallback onTap) =>
        TextButton(onPressed: onTap, child: Text(strings.restore));
    return OngakuSettingsGroup(
      title: strings.groupHidden,
      tint: const Color(0xFF8E8E93),
      children: [
        // Breeze 2.3: the artists set aside are listed once, on « Titres et
        // artistes masqués » (the same list); this row leads there.
        if (blocked.isNotEmpty)
          OngakuSettingsRow(
            key: const ValueKey('ondea-hidden-artists-link'),
            title: FiltresStrings.of(context).hiddenTitle,
            description: ReglagesStrings.of(context)
                .hiddenArtists(blocked.length),
            icon: Icons.person_off_outlined,
            onTap: () => context.push(ondeaHiddenPath),
          ),
        if (blocked.isEmpty && less.isEmpty)
          OngakuSettingsRow(
            title: strings.nothingHidden,
            icon: Icons.check_circle_outline_rounded,
          ),
        for (final song in less)
          OngakuSettingsRow(
            key: ValueKey('ondea-less-${song.id}'),
            title: song.title.isEmpty ? song.id : song.title,
            description: [
              strings.hiddenSongs,
              if (song.artist.isNotEmpty) song.artist,
            ].join(' · '),
            icon: Icons.thumb_down_alt_outlined,
            textColor: colorScheme.onSurface,
            trailing: restore(() => OndeaReco.restoreSong(song.id)),
          ),
      ],
    );
  }

  Widget _resetGroup(BuildContext context, RecoStrings strings) {
    final colorScheme = Theme.of(context).colorScheme;
    return OngakuSettingsGroup(
      title: strings.groupReset,
      tint: colorScheme.error,
      children: [
        OngakuSettingsRow(
          key: const ValueKey('ondea-reset-taste'),
          title: strings.reset,
          description: strings.resetDesc,
          icon: Icons.restart_alt_rounded,
          textColor: colorScheme.error,
          onTap: () => _confirmReset(context, strings),
        ),
      ],
    );
  }

  Future<void> _confirmReset(BuildContext context, RecoStrings strings) async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.restart_alt_rounded, color: colorScheme.error),
        title: Text(strings.resetQuestion),
        content: Text(strings.resetBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            key: const ValueKey('ondea-reset-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.reset),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await OndeaReco.reset();
    if (context.mounted) showToast(context, strings.resetDone);
  }
}

/// A favourite artist: rank, initial, name, when it is heard, a bar of how
/// much compared with the first, and "Ne plus recommander".
class _ArtistRow extends StatelessWidget {
  const _ArtistRow({
    super.key,
    required this.rank,
    required this.artist,
    required this.share,
    required this.when,
    required this.blockLabel,
    required this.onBlock,
  });

  final int rank;
  final FavoriteArtist artist;
  final double share;
  final String when;
  final String blockLabel;
  final VoidCallback onBlock;

  static const _colors = [
    [Color(0xFFFF5F6D), Color(0xFF8E2DE2)],
    [Color(0xFF00C9A7), Color(0xFF2C73D2)],
    [Color(0xFFFFB347), Color(0xFFE94E77)],
    [Color(0xFF7F7FD5), Color(0xFF86A8E7)],
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final name = artist.name.trim();
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final colors = _colors[(rank - 1) % _colors.length];
    return Semantics(
      label: '$rank. $name${when.isEmpty ? '' : ', $when'}',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors,
                    ),
                  ),
                  child: Text(
                    initial,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 5),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: share),
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : OngakuMotion.slow,
                        curve: OngakuMotion.curve,
                        builder: (context, value, _) => ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: math.max(0.02, value),
                            minHeight: 4,
                            color: colors.first,
                            backgroundColor: colorScheme.onSurface.withValues(
                              alpha: 0.08,
                            ),
                          ),
                        ),
                      ),
                      if (when.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          when,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.55,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: blockLabel,
                onPressed: onBlock,
                icon: Icon(
                  Icons.person_off_outlined,
                  size: 20,
                  color: colorScheme.onSurface.withValues(alpha: 0.45),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Familier ↔ Découverte: the share of discoveries in the mixes.
class _BalanceRow extends StatelessWidget {
  const _BalanceRow();

  @override
  Widget build(BuildContext context) {
    final strings = RecoStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 12.5,
      color: colorScheme.onSurface.withValues(alpha: 0.55),
    );
    return ValueListenableBuilder<double>(
      valueListenable: recoDiscoveryShare,
      builder: (context, share, _) {
        final percent = (share * 100).round();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.balanceValue(percent),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(strings.balanceDesc, style: muted),
              Slider(
                key: const ValueKey('ondea-discovery-share'),
                value: share.clamp(0.0, maxDiscoveryShare),
                max: maxDiscoveryShare,
                divisions: 6,
                label: strings.balanceValue(percent),
                semanticFormatterCallback: (value) =>
                    strings.balanceValue((value * 100).round()),
                onChanged: (value) =>
                    recoDiscoveryShare.value = (value * 10).round() / 10,
              ),
              Row(
                children: [
                  Icon(
                    Icons.favorite_rounded,
                    size: 14,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(child: Text(strings.familiar, style: muted)),
                  const Spacer(),
                  Flexible(
                    child: Text(
                      strings.discovery,
                      style: muted,
                      textAlign: TextAlign.end,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.explore_rounded,
                    size: 14,
                    color: colorScheme.primary,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
