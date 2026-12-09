/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';

/// The « Musique libre » results of the unified search: songs (a few under
/// « Tout », all of them under the « Musique libre » chip), then artists,
/// albums and playlists, each marked with its catalogue.
List<Widget> freeMusicSearchSlivers(
  BuildContext context,
  CatalogueSearchResult result, {
  bool preview = false,
  VoidCallback? onSeeAll,
}) {
  if (result.isEmpty) return const [];
  final strings = CatalogueStrings.of(context);
  final tracks = preview ? result.tracks.take(4).toList() : result.tracks;
  final collections = result.collections;
  return [
    SliverToBoxAdapter(
      child: OngakuSectionTitle(
        key: const ValueKey('ondea-search-free-music'),
        title: strings.freeMusic,
        onTap: preview ? onSeeAll : null,
      ),
    ),
    // Grouped by catalogue, each group under its badge.
    for (final catalogue in {for (final t in tracks) t.catalogue}) ...[
      SliverToBoxAdapter(child: _BadgeLine(catalogue)),
      CatalogueSongsSliver(
        tracks: [
          for (final t in tracks)
            if (t.catalogue == catalogue) t,
        ],
      ),
    ],
    if (collections.isNotEmpty)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: CatalogueCollectionShelf(items: collections, showBadges: true),
        ),
      ),
  ];
}

/// The catalogue of the songs below, as a small badge.
class _BadgeLine extends StatelessWidget {
  const _BadgeLine(this.catalogue);

  final FreeCatalogue catalogue;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 4, margin, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: CatalogueBadge(catalogue),
      ),
    );
  }
}
