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
import 'package:musify/ongaku/bibliotheque/library_filters.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/transfert/transfer_progress.dart'
    show ondeaTransferPath;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Library > Playlists: folders first, then the listener's playlists, the
/// YouTube playlists they added and the playlists they liked, as a grid of
/// covers or a list. Long press (or ⋯) to pin, move to a folder or delete.
class OndeaPlaylistsPage extends StatefulWidget {
  const OndeaPlaylistsPage({super.key});

  @override
  State<OndeaPlaylistsPage> createState() => _OndeaPlaylistsPageState();
}

class _OndeaPlaylistsPageState extends State<OndeaPlaylistsPage> {
  /// YouTube playlists added by link: their titles come from the network,
  /// fetched again only when that list or the folders change.
  Future<List<dynamic>>? _added;
  Object? _addedFor;

  Future<List<dynamic>> _addedPlaylists() {
    final key = (userPlaylists.value, userPlaylistFolders.value);
    if (_added == null || _addedFor != key) {
      _addedFor = key;
      _added = userPlaylists.value.isEmpty
          ? Future.value(const [])
          : getUserPlaylistsNotInFolders();
    }
    return _added!;
  }

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final l10n = context.l10n!;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          offlineMode,
          userCustomPlaylists,
          userPlaylistFolders,
          userPlaylists,
          userLikedPlaylists,
          offlinePlaylistService.offlinePlaylists,
          ondeaCollectionLayout,
          pinnedPlaylistIds,
          // Breeze 2.3: smart playlists and folder places.
          smartPlaylists,
          folderItems,
          libraryPoolVersion,
        ]),
        builder: (context, _) {
          final offline = offlineMode.value;
          final layout = ondeaCollectionLayout.value;
          final folders = offline
              ? userPlaylistFolders.value
                    .where(PlaylistUtils.folderHasOfflinePlaylists)
                    .toList()
              : userPlaylistFolders.value;
          final mine = offline
              ? PlaylistUtils.filterOfflinePlaylistsNotInFolders(
                  offlinePlaylistService.offlinePlaylists.value
                      .where((p) => p is Map && !isArtistPlaylist(p))
                      .toList(),
                  folders,
                ).whereType<Map>().toList()
              : [...smartItemsAtRoot(), ...getPlaylistsNotInFolders()];
          final inFolders = keysInSomeFolder();
          final liked = offline
              ? const <Map>[]
              : getLikedPlaylistItems()
                    .where(
                      (p) =>
                          p['isAlbum'] != true &&
                          !inFolders.contains(p['ytid']?.toString()),
                    )
                    .toList();
          final hasAdded = !offline && userPlaylists.value.isNotEmpty;
          final empty =
              folders.isEmpty && mine.isEmpty && liked.isEmpty && !hasAdded;

          return CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: l10n.playlists,
                  showBack: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const OndeaLayoutButton(),
                      if (!offline)
                        IconButton(
                          tooltip: l10n.addPlaylist,
                          onPressed: () => showOndeaAddMenu(context),
                          icon: Icon(
                            Icons.add_rounded,
                            size: 28,
                            color: colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (empty)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: Icons.queue_music_rounded,
                    title: strings.noPlaylists,
                    body: offline ? null : strings.noPlaylistsBody,
                    action: offline ? null : strings.newPlaylist,
                    onAction: () => showCreatePlaylistDialog(context),
                    secondaryAction: offline
                        ? null
                        : TransfertStrings.of(context).title,
                    onSecondaryAction: () => context.push(ondeaTransferPath),
                  ),
                ),
              if (folders.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: OndeaSectionHeader(
                    title: strings.folders,
                    trailing: offline
                        ? null
                        : IconButton(
                            tooltip: strings.newFolder,
                            onPressed: () => ondeaCreateFolder(context),
                            icon: Icon(
                              Icons.create_new_folder_outlined,
                              color: colorScheme.primary,
                            ),
                          ),
                  ),
                ),
                OndeaCollectionSliver(
                  items: folders,
                  layout: layout,
                  menus: !offline,
                ),
              ],
              if (mine.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: OndeaSectionHeader(
                    title: offline
                        ? strings.downloadedPlaylists
                        : strings.myPlaylists,
                  ),
                ),
                OndeaCollectionSliver(items: mine, layout: layout),
              ],
              if (hasAdded)
                FutureBuilder<List<dynamic>>(
                  future: _addedPlaylists(),
                  builder: (context, snapshot) {
                    final added = (snapshot.data ?? const [])
                        .whereType<Map>()
                        .toList();
                    if (added.isEmpty) {
                      return const SliverToBoxAdapter();
                    }
                    return SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: OndeaSectionHeader(
                            title: strings.addedPlaylists,
                          ),
                        ),
                        OndeaCollectionSliver(items: added, layout: layout),
                      ],
                    );
                  },
                ),
              if (liked.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: OndeaSectionHeader(title: strings.likedPlaylists),
                ),
                OndeaCollectionSliver(items: liked, layout: layout),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}
