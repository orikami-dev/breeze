/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: the pages of collections on a TV (« Voir tout », a chart, a
/// genre, a mood, a YouTube Music category; Bibliothèque > Playlists,
/// Artistes, Albums). A header (Lire and Aléatoire, the remote on Lire,
/// where the phone page has a play button), then lines of large cards:
/// Left and Right along a line, Up and Down keep the column, Left on the
/// first card opens the rail. The lines are built as they come into view.
library;

import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show ondeaOpenLibraryItem;
import 'package:musify/ongaku/explore/explore_browse_page.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_loader.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart'
    show ondeaVisibleExploreItems, openExploreItem;
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart'
    show smartItemsAtRoot;
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_lists.dart';
import 'package:musify/ongaku/tv/tv_player.dart' show BreezeTvTransport;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// One card of a grid.
class BreezeTvGridItem {
  const BreezeTvGridItem({
    required this.artwork,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.round = false,
    this.onMenu,
  });

  final Widget artwork;
  final String title;
  final String? subtitle;
  final bool round;
  final VoidCallback onTap;

  /// OK held, or the menu key (needs the card's context for the list).
  final void Function(BuildContext context)? onMenu;
}

/// A part of a grid page, under its own title.
class BreezeTvGridSection {
  const BreezeTvGridSection({this.title, required this.items});

  final String? title;
  final List<BreezeTvGridItem> items;
}

/// A page of collections on a TV.
class BreezeTvGridView extends StatelessWidget {
  const BreezeTvGridView({
    super.key,
    required this.title,
    required this.sections,
    this.eyebrow,
    this.artwork,
    this.onPlay,
    this.onShuffle,
    this.message,
    this.busy = false,
    this.onRetry,
  });

  final String title;
  final List<BreezeTvGridSection> sections;

  /// With [artwork] and [onPlay]: a header with Lire (and Aléatoire);
  /// without: the page's title only.
  final String? eyebrow;
  final Widget? artwork;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  /// A line instead of the cards (loading, nothing, failed).
  final String? message;
  final bool busy;
  final VoidCallback? onRetry;

  /// Cards per line in [width].
  static int columnsFor(double width) {
    final room =
        width - TvMetrics.pageStart - TvMetrics.pageEnd + TvMetrics.gap;
    return (room / (TvMetrics.card + TvMetrics.gap)).floor().clamp(2, 12);
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final onPlay = this.onPlay;
    final onShuffle = this.onShuffle;
    final artwork = this.artwork;
    final message = this.message;
    final header = onPlay != null && artwork != null;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final columns = columnsFor(constraints.maxWidth);
          // Section titles and lines of cards, in the order of the page.
          final entries = <Object>[];
          for (final section in sections) {
            if (section.items.isEmpty) continue;
            final name = section.title;
            if (name != null && name.isNotEmpty && sections.length > 1) {
              entries.add(name);
            }
            for (var i = 0; i < section.items.length; i += columns) {
              entries.add(
                section.items.sublist(
                  i,
                  (i + columns).clamp(0, section.items.length),
                ),
              );
            }
          }
          final firstLine = entries.indexWhere((e) => e is List);
          return BreezeTvPage(
            band: 120,
            keepStart: true,
            lazyCount: entries.length,
            lazyBuilder: (context, index) {
              final entry = entries[index];
              if (entry is String) return _SectionTitle(entry);
              return _GridLine(
                key: ValueKey('breeze-tv-grid-$index'),
                items: entry as List<BreezeTvGridItem>,
                autofocus: !header && index == firstLine,
              );
            },
            footer: [if (entries.isNotEmpty) BreezeTvHint(tv.remoteHint)],
            children: [
              if (header)
                BreezeTvHero(
                  key: const ValueKey('breeze-tv-list-header'),
                  size: 120,
                  artwork: artwork,
                  eyebrow: eyebrow ?? '',
                  title: title,
                  buttons: [
                    BreezeTvButton(
                      key: const ValueKey('breeze-tv-list-play'),
                      autofocus: true,
                      icon: Icons.play_arrow_rounded,
                      label: tv.play,
                      onTap: onPlay,
                    ),
                    if (onShuffle != null)
                      BreezeTvButton(
                        key: const ValueKey('breeze-tv-list-shuffle'),
                        icon: Icons.shuffle_rounded,
                        label: tv.shuffle,
                        onTap: onShuffle,
                      ),
                  ],
                )
              else
                BreezeTvTitle(title),
              if (message != null)
                BreezeTvMessage(
                  message,
                  busy: busy,
                  action: onRetry == null
                      ? null
                      : NavigationStrings.of(context).retry,
                  onAction: onRetry,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        12,
        TvMetrics.pageEnd,
        0,
      ),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: TvMetrics.rowTitle,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

/// One line of a grid: a row of the page whose cards keep their column.
class _GridLine extends StatelessWidget {
  const _GridLine({super.key, required this.items, this.autofocus = false});

  final List<BreezeTvGridItem> items;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return BreezeTvRow.custom(
      grid: true,
      itemCount: items.length,
      child: SizedBox(
        height: BreezeTvCard.shelfHeight(context),
        child: Padding(
          padding: const EdgeInsets.only(left: TvMetrics.pageStart),
          child: Row(
            children: [
              for (final (index, item) in items.indexed)
                Padding(
                  padding: const EdgeInsets.only(right: TvMetrics.gap),
                  child: BreezeTvRowItem(
                    index: index,
                    child: Builder(
                      builder: (context) {
                        final onMenu = item.onMenu;
                        return BreezeTvCard(
                          autofocus: autofocus && index == 0,
                          artwork: item.artwork,
                          title: item.title,
                          subtitle: item.subtitle,
                          round: item.round,
                          onTap: item.onTap,
                          onMenu: onMenu == null ? null : () => onMenu(context),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- explore

/// The cards of Explore items: OK opens (a song plays its section from it,
/// through the remote's player).
List<BreezeTvGridItem> breezeTvExploreItems(
  BuildContext context,
  ExploreSection section,
) {
  final items = ondeaVisibleExploreItems(section.items);
  final songs = [
    for (final item in items)
      if (item.kind == ExploreKind.song) item.toSongMap(),
  ];
  return [
    for (final item in items)
      BreezeTvGridItem(
        artwork: OngakuCoverImage(item.image),
        title: item.title,
        subtitle: item.subtitle,
        round: item.kind == ExploreKind.artist,
        onTap: () {
          if (item.kind == ExploreKind.song) {
            final index = songs.indexWhere((s) => s['ytid'] == item.id);
            breezeTvPlaySong(
              item.toSongMap(),
              list: songs,
              index: index < 0 ? 0 : index,
            );
          } else {
            openExploreItem(context, item, section: section);
          }
        },
        onMenu: (context) => showBreezeTvActions(
          context,
          title: item.title,
          subtitle: item.subtitle,
          artwork: OngakuCoverImage(item.image),
          actions: item.kind == ExploreKind.song
              ? breezeTvSongActions(context, item.toSongMap())
              : breezeTvCollectionActions(
                  context,
                  open: () => openExploreItem(context, item, section: section),
                ),
        ),
      ),
  ];
}

/// A browse page of Explore on a TV (the phone's ExploreBrowsePage: the
/// same cache key, loader and play button).
class BreezeTvBrowsePage extends StatelessWidget {
  const BreezeTvBrowsePage({super.key, required this.page});

  final ExploreBrowsePage page;

  @override
  Widget build(BuildContext context) {
    final strings = NavigationStrings.of(context);
    final tv = TvStrings.of(context);
    final art = BreezeTvTileArt(
      colors: page.colors,
      icon: page.icon ?? Icons.music_note_rounded,
    );
    Widget view({
      List<ExploreSection> sections = const [],
      String? message,
      bool busy = false,
      VoidCallback? retry,
    }) {
      Future<void> play({required bool shuffle}) async {
        final songs = await exploreBrowseSongs(sections);
        if (songs == null || songs.isEmpty) return;
        await BreezeTvTransport.instance.playAll(songs, shuffle: shuffle);
      }

      return BreezeTvGridView(
        title: page.title,
        eyebrow: strings.explore,
        artwork: art,
        sections: [
          for (final section in sections)
            BreezeTvGridSection(
              title: section.title,
              items: breezeTvExploreItems(context, section),
            ),
        ],
        onPlay: () => play(shuffle: page.shufflePlay),
        onShuffle: page.shufflePlay ? null : () => play(shuffle: true),
        message: message,
        busy: busy,
        onRetry: retry,
      );
    }

    return ExploreLoader<List<ExploreSection>>(
      cacheKey: page.cacheKey,
      read: cachedSections,
      fetch: page.fetch,
      save: saveSections,
      isEmpty: (sections) => sections.isEmpty,
      loading: (context) => view(message: tv.loading, busy: true),
      failed: (context, retry) =>
          view(message: strings.loadFailed, retry: retry),
      builder: (context, sections, stale) => view(
        sections: sections,
        message: stale ? strings.cachedNotice : null,
      ),
    );
  }
}

// ------------------------------------------------------------- library

/// The card of a library item (a playlist, an album, an artist): OK opens
/// it as the phone's library does; OK held: Lire, Ouvrir, Aléatoire.
BreezeTvGridItem breezeTvLibraryItem(
  BuildContext context,
  Map item, {
  bool round = false,
}) {
  // A folder has a name and its playlists, no cover.
  final folder = item.containsKey('playlists');
  final name = (item['title'] ?? item['name'])?.toString() ?? '';
  final artist = item['artist']?.toString();
  final songs = (item['list'] as List?)?.whereType<Map>().toList();
  void open() => ondeaOpenLibraryItem(context, item);
  final art = folder
      ? breezeTvIconArt(context, Icons.folder_rounded, label: name)
      : OngakuCoverImage(item['image']?.toString());
  return BreezeTvGridItem(
    artwork: art,
    title: name,
    subtitle: artist,
    round: round,
    onTap: open,
    onMenu: (context) => showBreezeTvActions(
      context,
      title: name,
      subtitle: artist,
      artwork: art,
      actions: breezeTvCollectionActions(context, open: open, songs: songs),
    ),
  );
}

/// Bibliothèque > Playlists, Artistes or Albums on a TV: the same lists as
/// the phone pages (OndeaPlaylistsPage, OngakuCollectionPage).
class BreezeTvLibraryGridPage extends StatelessWidget {
  const BreezeTvLibraryGridPage({super.key, required this.kind});

  /// `playlists`, `artists` or `albums`.
  final String kind;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final strings = OngakuStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        offlineMode,
        userCustomPlaylists,
        userLikedPlaylists,
        userPlaylistFolders,
      ]),
      builder: (context, _) {
        final offline = offlineMode.value;
        final List<Map> items;
        final String title;
        final String empty;
        switch (kind) {
          case 'artists':
            items = getLikedArtistItems(offlineOnly: offline);
            title = l10n.artists;
            empty = strings.libNoArtists;
          case 'albums':
            items = getLikedPlaylistItems()
                .where((p) => p['isAlbum'] == true)
                .toList();
            title = l10n.albums;
            empty = strings.libNoAlbums;
          default:
            items = [
              ...userPlaylistFolders.value.whereType<Map>(),
              if (!offline) ...smartItemsAtRoot(),
              ...getPlaylistsNotInFolders(),
              if (!offline)
                ...getLikedPlaylistItems().where((p) => p['isAlbum'] != true),
            ];
            title = l10n.playlists;
            empty = NavigationStrings.of(context).nothingHere;
        }
        return BreezeTvGridView(
          title: title,
          sections: [
            BreezeTvGridSection(
              items: [
                for (final item in items)
                  breezeTvLibraryItem(context, item, round: kind == 'artists'),
              ],
            ),
          ],
          message: items.isEmpty ? empty : null,
        );
      },
    );
  }
}
