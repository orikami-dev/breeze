/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/filtres/explicit_badge.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.3: [items] without explicit songs while « Masquer les titres
/// explicites » is on (Explore proposes them: hidden, not greyed).
List<ExploreItem> ondeaVisibleExploreItems(List<ExploreItem> items) {
  if (!OndeaFiltres.hideExplicit) return items;
  return [
    for (final item in items)
      if (!(item.explicit && item.kind == ExploreKind.song)) item,
  ];
}

ExploreSection ondeaVisibleSection(ExploreSection section) {
  final items = ondeaVisibleExploreItems(section.items);
  return identical(items, section.items)
      ? section
      : ExploreSection(title: section.title, items: items);
}

/// Path of a YouTube playlist page in the tab [context] belongs to (Home or
/// Explore, the two tabs with a playlist route).
String ondeaPlaylistPath(BuildContext context, String playlistId) {
  final base = NavigationManager.basePathFor(context);
  final tab = base == ondeaExplorePath ? base : NavigationManager.homePath;
  return '$tab/playlist/${Uri.encodeComponent(playlistId)}';
}

/// Opens an Explore entry: a playlist, a release or an artist page, or
/// plays a song with the other songs of its [section] after it.
Future<void> openExploreItem(
  BuildContext context,
  ExploreItem item, {
  ExploreSection? section,
}) async {
  switch (item.kind) {
    case ExploreKind.playlist:
      await context.push(
        ondeaPlaylistPath(context, item.id),
        extra: item.toPlaylistMap(),
      );
    case ExploreKind.album:
      await context.push(
        NavigationManager.albumPath(context, item.id),
        extra: item.toPlaylistMap(),
      );
    case ExploreKind.artist:
      await context.push(
        NavigationManager.artistPath(context, item.id),
        extra: {'ytid': item.id, 'title': item.title, 'image': ?item.image},
      );
    case ExploreKind.song:
      final songs = [
        for (final entry in ondeaVisibleExploreItems(section?.items ?? [item]))
          if (entry.kind == ExploreKind.song) entry,
      ];
      final index = songs.indexWhere((s) => s.id == item.id);
      try {
        await audioHandler.playPlaylistSong(
          playlist: {
            'title': section?.title ?? item.title,
            'list': [for (final song in songs) song.toSongMap()],
          },
          songIndex: index < 0 ? 0 : index,
        );
      } catch (_) {
        if (context.mounted) showToast(context, context.l10n!.error);
      }
  }
}

/// Square artwork (round for artists) with a title and subtitle under it.
class ExploreItemTile extends StatelessWidget {
  const ExploreItemTile({super.key, required this.item, this.onTap});

  final ExploreItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final artwork = OngakuCoverImage(item.image);
    if (item.kind == ExploreKind.artist) {
      final colorScheme = Theme.of(context).colorScheme;
      return OngakuPressable(
        onTap: onTap,
        child: Column(
          children: [
            AspectRatio(aspectRatio: 1, child: ClipOval(child: artwork)),
            const SizedBox(height: 8),
            Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }
    return OngakuSquareTile(
      // Breeze 2.3: the « E » of explicit songs, on the artwork's corner.
      artwork: item.explicit
          ? Stack(
              fit: StackFit.expand,
              children: [
                artwork,
                const Positioned(
                  left: 6,
                  bottom: 6,
                  child: OndeaExplicitBadge(color: Color(0xE6FFFFFF)),
                ),
              ],
            )
          : artwork,
      title: item.title,
      subtitle: item.subtitle,
      onTap: onTap,
    );
  }
}

double exploreSquareWidth(BuildContext context) =>
    ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);

/// A titled horizontal shelf of entries.
class ExploreShelf extends StatelessWidget {
  const ExploreShelf({
    super.key,
    required this.section,
    this.title,
    this.onSeeAll,
  });

  final ExploreSection section;
  final String? title;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: OndeaFiltres.store, // Breeze 2.3: explicit switch
    builder: (context, _) => _build(context, ondeaVisibleSection(section)),
  );

  Widget _build(BuildContext context, ExploreSection section) {
    final width = exploreSquareWidth(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OngakuSectionTitle(
          title: title ?? section.title,
          onTap: onSeeAll,
          shrinkToFit: true,
        ),
        OngakuShelf(
          height: width + 48 * textScale,
          itemWidth: width,
          itemCount: section.items.length,
          itemBuilder: (context, index) {
            final item = section.items[index];
            return ExploreItemTile(
              item: item,
              onTap: () => openExploreItem(context, item, section: section),
            );
          },
        ),
      ],
    );
  }
}

/// Every entry of a section in a grid, for the full pages.
class ExploreGrid extends StatelessWidget {
  const ExploreGrid({super.key, required this.section});

  final ExploreSection section;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: OndeaFiltres.store, // Breeze 2.3: explicit switch
    builder: (context, _) => _build(context, ondeaVisibleSection(section)),
  );

  Widget _build(BuildContext context, ExploreSection section) {
    final margin = ongakuPageMargin(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - margin * 2;
        final columns = (width / 170).floor().clamp(2, 8);
        final itemWidth = (width - 14 * (columns - 1)) / columns;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            itemCount: section.items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 14,
              mainAxisSpacing: 18,
              // Artwork, then a title and a subtitle line.
              mainAxisExtent: itemWidth + 50 * textScale,
            ),
            itemBuilder: (context, index) {
              final item = section.items[index];
              return ExploreItemTile(
                item: item,
                onTap: () => openExploreItem(context, item, section: section),
              );
            },
          ),
        );
      },
    );
  }
}

/// A big gradient card of a chart ("Top France").
class ExploreChartCard extends StatelessWidget {
  const ExploreChartCard({
    super.key,
    required this.title,
    required this.caption,
    required this.colors,
    required this.onTap,
    this.badge,
  });

  final String title;
  final String caption;
  final List<Color> colors;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: onTap,
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(18),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors,
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -24,
                  top: -30,
                  child: Text(
                    badge ?? '',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 120,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -6,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.trending_up_rounded,
                        color: Colors.white.withValues(alpha: 0.9),
                        size: 26,
                      ),
                      const Spacer(),
                      Text(
                        caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          color: Colors.white,
                          fontSize: 22,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A pill button ("Autres pays", a mood chip).
class OndeaPillButton extends StatelessWidget {
  const OndeaPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.colors,
    this.trailingIcon,
  });

  final String label;
  final IconData? icon;
  final IconData? trailingIcon;

  /// A gradient background with white text, or a quiet grey one when null.
  final List<Color>? colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final filled = colors != null;
    final foreground = filled ? Colors.white : colorScheme.onSurface;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: filled
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors!,
                  )
                : null,
            color: filled
                ? null
                : colorScheme.onSurface.withValues(alpha: 0.07),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  color: foreground,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 18, color: foreground),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Strings of an Explore entry kind, for captions.
String exploreKindLabel(BuildContext context, ExploreKind kind) {
  final strings = NavigationStrings.of(context);
  return switch (kind) {
    ExploreKind.playlist => strings.playlist,
    ExploreKind.album => strings.album,
    ExploreKind.artist => strings.artist,
    ExploreKind.song => strings.song,
  };
}
