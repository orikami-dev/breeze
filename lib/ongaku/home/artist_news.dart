/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: Home's one « Nouveautés de vos artistes ».
///
/// Until 3.0 Home had two shelves for nearly the same thing:
/// « Nouveautés de vos artistes » (`HomeFeed.releases`: the latest albums
/// of the four artists heard most, read from their artist pages when Home
/// loads) and « Sorties de vos artistes » (`BreezeSorties`: what came out
/// for the artists followed in Bibliothèque since the app last looked, a
/// dot on the new ones). Both are joined here, one card per release.
library;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/ongaku/decouverte/sorties_page.dart'
    show breezeOpenSortie, breezeSortiesPath;
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/navigation/ondea_skeleton.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/router_service.dart';

/// Releases on the shelf at most.
const artistNewsLimit = 16;

/// One card of « Nouveautés de vos artistes ».
@immutable
class ArtistNews {
  const ArtistNews({
    required this.id,
    required this.title,
    required this.artist,
    this.image,
    this.year,
    this.type,
    this.sortie,
    this.album,
  });

  /// YouTube Music browse id of the release.
  final String id;
  final String title;
  final String artist;
  final String? image;
  final int? year;
  final String? type;

  /// Set when it comes from a followed artist (« Sorties »).
  final SortieRelease? sortie;

  /// The album map of Home's feed, when it comes from there only.
  final Map<String, dynamic>? album;

  /// Not opened yet: a followed artist's release with its dot.
  bool get isNew => sortie != null && !sortie!.opened;

  String get subtitle => [
    artist,
    type,
    year?.toString(),
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

  /// The map Musify's album page expects.
  Map<String, dynamic> get albumMap => sortie?.toAlbumMap() ?? album ?? {};
}

/// The followed artists' releases ([sorties], newest first) and those of
/// the artists heard most ([feed], `HomeFeed.releases`) as one list: one
/// card per id (the followed artist's one wins, it carries the dot), newest
/// first by year; in one year the followed artists' come first, in their
/// order (found last first), then the feed's, in its order. A release with
/// no year counts as of [now]'s year when a followed artist's (it was just
/// found), else as the oldest.
List<ArtistNews> mergeArtistNews(
  List<SortieRelease> sorties,
  List<Map<String, dynamic>> feed, {
  required DateTime now,
  int limit = artistNewsLimit,
}) {
  final seen = <String>{};
  final items = <(int, int, ArtistNews)>[];
  for (final release in sorties) {
    if (!seen.add(release.id)) continue;
    items.add((
      release.year ?? now.year,
      items.length,
      ArtistNews(
        id: release.id,
        title: release.title,
        artist: release.artist,
        image: release.image,
        year: release.year,
        type: release.type,
        sortie: release,
      ),
    ));
  }
  for (final release in feed) {
    final id = release['ytid']?.toString() ?? '';
    final title = release['title']?.toString() ?? '';
    if (id.isEmpty || title.isEmpty || !seen.add(id)) continue;
    final year = int.tryParse(release['year']?.toString() ?? '');
    final image = release['image']?.toString();
    items.add((
      year ?? 0,
      items.length,
      ArtistNews(
        id: id,
        title: title,
        artist: release['artist']?.toString() ?? '',
        image: image != null && image.isNotEmpty ? image : null,
        year: year,
        album: release,
      ),
    ));
  }
  items.sort((a, b) {
    final byYear = b.$1.compareTo(a.$1);
    return byYear != 0 ? byYear : a.$2.compareTo(b.$2);
  });
  return [for (final item in items.take(limit)) item.$3];
}

/// Opens [news]'s album page (and takes the dot off a followed artist's).
void openArtistNews(BuildContext context, ArtistNews news) {
  final sortie = news.sortie;
  if (sortie != null) {
    breezeOpenSortie(context, sortie);
    return;
  }
  unawaited(
    context.push(
      NavigationManager.albumPath(context, news.id),
      extra: news.albumMap,
    ),
  );
}

/// Home's « Nouveautés de vos artistes »: the releases of the followed
/// artists and of those heard most, newest first, a dot on those not opened
/// yet. The title opens « Sorties » when a followed artist has one. Nothing
/// when there is nothing (a skeleton while Home's first load runs).
class BreezeArtistNewsShelf extends StatelessWidget {
  const BreezeArtistNewsShelf({
    super.key,
    required this.feed,
    this.waiting = false,
  });

  /// `HomeFeed.releases`.
  final List<Map<String, dynamic>> feed;

  /// Home's feed is loading and may bring releases.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SortiesState>(
      valueListenable: BreezeSorties.state,
      builder: (context, state, _) {
        final width = ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);
        final news = mergeArtistNews(state.releases, feed, now: DateTime.now());
        if (news.isEmpty) {
          return waiting
              ? OndeaSkeletonShelf(itemWidth: width, count: 4)
              : const SizedBox.shrink();
        }
        final height =
            width +
            48 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
        final colorScheme = Theme.of(context).colorScheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OngakuSectionTitle(
              title: NavigationStrings.of(context).newFromArtists,
              onTap: state.releases.isEmpty
                  ? null
                  : () => context.push(breezeSortiesPath),
            ),
            OngakuShelf(
              height: height,
              itemWidth: width,
              itemCount: news.length,
              itemBuilder: (context, index) {
                final item = news[index];
                return Stack(
                  children: [
                    OngakuSquareTile(
                      artwork: OngakuCoverImage(item.image),
                      title: item.title,
                      subtitle: item.subtitle,
                      onTap: () => openArtistNews(context, item),
                    ),
                    if (item.isNew)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          key: const ValueKey('breeze-artist-news-dot'),
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colorScheme.surface,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}
