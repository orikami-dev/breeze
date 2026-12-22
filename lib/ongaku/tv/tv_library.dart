/*
 *     Breeze — an Apple Music style edition of Musify.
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
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show ondeaOpenLibraryItem;
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/l10n/ensemble_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/podcast_strings.dart';
import 'package:musify/ongaku/l10n/serveurs_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/screens/ongaku_library_page.dart'
    show
        ongakuHiddenLibraryCategories,
        ongakuLibraryOrder,
        ongakuOrderedCategories,
        ongakuRecentlyAdded;
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_home.dart' show breezeTvSongShelf;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Breeze 3.0 (tv10): Bibliothèque on a TV. A shelf of large collection
/// cards (Playlists, Artistes, Albums, Titres, Favoris…, in the order and
/// with the choices made on the phone), then the pinned items, the
/// playlists, what was added lately, the favourite songs and the
/// downloads. OK opens or plays; a long press gives the actions.
class BreezeTvLibraryPage extends StatelessWidget {
  const BreezeTvLibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          pinnedPlaylistIds,
          offlineMode,
          userCustomPlaylists,
          userLikedPlaylists,
          ongakuHiddenLibraryCategories,
          ongakuLibraryOrder,
          ondeaOfflineSongsView,
          userLikedSongsList,
          localSongs,
          ServerStore.instance.servers,
        ]),
        builder: (context, _) {
          final offline = offlineMode.value;
          final tv = TvStrings.of(context);
          final playlists = offline
              ? const <Map>[]
              : [
                  ...userCustomPlaylists.value.whereType<Map>(),
                  ...userLikedPlaylists.value.whereType<Map>(),
                ];
          final recent = offline
              ? const <Map>[]
              : ongakuRecentlyAdded(
                  liked: userLikedPlaylists.value.whereType<Map>().toList(),
                  custom: userCustomPlaylists.value.whereType<Map>().toList(),
                  limit: 12,
                );
          return BreezeTvPage(
            children: [
              BreezeTvTitle(context.l10n!.library),
              _collections(context, offline),
              _items(
                context,
                key: const ValueKey('breeze-tv-library-pinned'),
                title: tv.pinned,
                items: resolvePinnedPlaylists(pinnedPlaylistIds.value),
              ),
              _items(
                context,
                key: const ValueKey('breeze-tv-library-playlists'),
                title: tv.playlists,
                items: playlists,
              ),
              _items(
                context,
                key: const ValueKey('breeze-tv-library-recent'),
                title: tv.recentlyAdded,
                items: recent,
              ),
              if (!offline)
                breezeTvSongShelf(
                  context,
                  key: const ValueKey('breeze-tv-library-liked'),
                  title: tv.likedSongs,
                  songs: userLikedSongsList.value
                      .whereType<Map>()
                      .take(40)
                      .toList(),
                ),
              breezeTvSongShelf(
                context,
                key: const ValueKey('breeze-tv-library-downloaded'),
                title: OngakuStrings.of(context).libDownloaded,
                songs: ondeaOfflineSongsView.value
                    .whereType<Map>()
                    .take(40)
                    .toList(),
              ),
              BreezeTvHint(tv.remoteHint),
            ],
          );
        },
      ),
    );
  }

  Widget _collections(BuildContext context, bool offline) {
    final hidden = ongakuHiddenLibraryCategories.value;
    final categories = ongakuOrderedCategories(ongakuLibraryOrder.value)
        .where((c) => !c.online || !offline)
        .where((c) => c.id != 'servers' || ServerStore.instance.hasServers)
        .where((c) => !hidden.contains(c.id))
        // Breeze 3.2: the galaxy is made for fingers.
        .where((c) => c.id != 'galaxy')
        .toList();
    final primary = Theme.of(context).colorScheme.primary;
    final hsl = HSLColor.fromColor(primary);
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-library-collections'),
      title: TvStrings.of(context).collections,
      itemCount: categories.length,
      itemWidth: TvMetrics.wideCard,
      height: BreezeTvCard.shelfHeight(
        context,
        width: TvMetrics.wideCard,
        aspectRatio: 1.6,
      ),
      itemBuilder: (context, index) {
        final category = categories[index];
        final label = breezeTvCategoryLabel(context, category.id);
        // A hue walk from the theme's colour, one step per card.
        final hue = (hsl.hue + index * 26) % 360;
        return BreezeTvCard(
          key: ValueKey('breeze-tv-collection-${category.id}'),
          width: TvMetrics.wideCard,
          aspectRatio: 1.6,
          artwork: BreezeTvTileArt(
            colors: [
              hsl.withHue(hue).withLightness(0.55).toColor(),
              hsl.withHue((hue + 30) % 360).withLightness(0.32).toColor(),
            ],
            icon: category.icon,
            label: label,
          ),
          title: label,
          onTap: () => context.push(category.path),
        );
      },
    );
  }

  Widget _items(
    BuildContext context, {
    required Key key,
    required String title,
    required List<Map> items,
  }) {
    return BreezeTvRow.shelf(
      key: key,
      title: title,
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final item = items[index];
        final name = item['title']?.toString() ?? '';
        final songs = (item['list'] as List?)?.whereType<Map>().toList();
        final artist = item['artist']?.toString();
        void open() => ondeaOpenLibraryItem(context, item);
        return BreezeTvCard(
          artwork: OngakuCoverImage(item['image']?.toString()),
          title: name,
          subtitle: artist,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: name,
            subtitle: artist,
            artwork: OngakuCoverImage(item['image']?.toString()),
            actions: breezeTvCollectionActions(
              context,
              open: open,
              songs: songs,
            ),
          ),
        );
      },
    );
  }
}

/// The name of a Library collection (the phone's rows say the same).
String breezeTvCategoryLabel(BuildContext context, String id) {
  final l10n = context.l10n!;
  final strings = OngakuStrings.of(context);
  return switch (id) {
    'playlists' => l10n.playlists,
    'artists' => l10n.artists,
    'albums' => l10n.albums,
    'songs' => strings.libSongs,
    'liked' => strings.libLiked,
    'downloaded' => strings.libDownloaded,
    'localFiles' => strings.localFiles,
    'recents' => strings.recentlyPlayed,
    'podcasts' => PodcastStrings.of(context).podcasts,
    'servers' => ServeursStrings.of(context).servers,
    'travel' => DecouverteStrings.of(context).travel,
    'ensemble' => EnsembleStrings.of(context).title,
    _ => strings.libRadio,
  };
}
