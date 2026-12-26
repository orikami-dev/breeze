/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.3: the moods and the genres on a TV: the car's tiles, same
/// colours, same icons, same order (explore_tiles.dart has them once, and
/// scripts/make_auto_art.py draws the car's from there).
library;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart'
    show ondeaExplorePath;
import 'package:musify/ongaku/tv/tv_widgets.dart';

/// One tile of a [breezeTvTileShelf].
typedef BreezeTvTile = ({
  String title,
  IconData icon,
  List<Color> colors,
  VoidCallback open,
});

/// A shelf of wide coloured tiles.
Widget breezeTvTileShelf(
  BuildContext context, {
  Key? key,
  required String title,
  required List<BreezeTvTile> tiles,
}) => BreezeTvRow.shelf(
  key: key,
  title: title,
  itemCount: tiles.length,
  itemWidth: TvMetrics.wideCard,
  height: BreezeTvCard.shelfHeight(
    context,
    width: TvMetrics.wideCard,
    aspectRatio: 2,
  ),
  itemBuilder: (context, index) {
    final tile = tiles[index];
    return BreezeTvCard(
      width: TvMetrics.wideCard,
      aspectRatio: 2,
      artwork: BreezeTvTileArt(
        colors: tile.colors,
        icon: tile.icon,
        label: tile.title,
      ),
      title: tile.title,
      onTap: tile.open,
    );
  },
);

/// The six moods, opened under [root] (`/home` or `/explore`).
Widget breezeTvMoodShelf(
  BuildContext context, {
  Key? key,
  required String title,
  required String root,
}) {
  final strings = NavigationStrings.of(context);
  return breezeTvTileShelf(
    context,
    key: key,
    title: title,
    tiles: [
      for (final mood in ondeaMoods)
        (
          title: strings.mood(mood.key),
          icon: mood.icon,
          colors: mood.colors,
          open: () => context.push('$root/mood/${mood.key}'),
        ),
    ],
  );
}

/// The sixteen genres.
Widget breezeTvGenreShelf(
  BuildContext context, {
  Key? key,
  required String title,
}) {
  final strings = NavigationStrings.of(context);
  return breezeTvTileShelf(
    context,
    key: key,
    title: title,
    tiles: [
      for (final genre in ondeaGenres)
        (
          title: strings.genre(genre.key),
          icon: genre.icon,
          colors: genre.colors,
          open: () => context.push('$ondeaExplorePath/genre/${genre.key}'),
        ),
    ],
  );
}
