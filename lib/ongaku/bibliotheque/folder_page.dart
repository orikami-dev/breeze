/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/bibliotheque/library_filters.dart';
import 'package:musify/ongaku/bibliotheque/library_widgets.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Whether Musify's folder route shows [OndeaFolderPage] (a getter, so the
/// upstream page stays compiled and merges cleanly).
bool get ondeaFolderPages => true;

/// A folder of playlists: its covers, its playlists as a grid or a list,
/// and its actions (add playlists, rename, delete).
class OndeaFolderPage extends StatelessWidget {
  const OndeaFolderPage({
    super.key,
    required this.folderId,
    required this.folderName,
  });

  final String folderId;

  /// Name from the route, shown until the folder is found.
  final String folderName;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);

    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          userPlaylistFolders,
          offlineMode,
          ondeaCollectionLayout,
          pinnedPlaylistIds,
          // Breeze 2.3: smart and followed playlists in the folder.
          smartPlaylists,
          folderItems,
          userLikedPlaylists,
          libraryPoolVersion,
        ]),
        builder: (context, _) {
          final folder = userPlaylistFolders.value
              .where((f) => f['id']?.toString() == folderId)
              .firstOrNull;
          final offline = offlineMode.value;
          final all = folder == null
              ? const <Map>[]
              : [
                  ...getPlaylistsInFolder(folderId),
                  ...extraItemsInFolder(folderId),
                ];
          final playlists = offline
              ? all.where(PlaylistUtils.isPlaylistOffline).toList()
              : all;
          final name = folder?['name']?.toString() ?? folderName;

          return CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: name,
                  showBack: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const OndeaLayoutButton(),
                      if (folder != null && !offline)
                        _FolderMenu(folder: folder),
                    ],
                  ),
                ),
              ),
              if (folder != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(margin, 18, margin, 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 92,
                          height: 92,
                          child: ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(14),
                            child: OndeaItemArtwork(folder),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.playlistCount(playlists.length),
                                style: TextStyle(
                                  fontSize: 15,
                                  color: colorScheme.onSurface.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                              if (!offline) ...[
                                const SizedBox(height: 8),
                                FilledButton.tonalIcon(
                                  onPressed: () => showOndeaAddToFolderSheet(
                                    context,
                                    folder,
                                  ),
                                  icon: const Icon(Icons.add_rounded),
                                  label: Text(strings.addPlaylists),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (playlists.isEmpty)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: Icons.folder_open_rounded,
                    title: strings.folderEmpty,
                    body: offline ? null : strings.folderEmptyBody,
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: OndeaSectionHeader(title: strings.inFolder),
                ),
                OndeaCollectionSliver(
                  items: playlists,
                  layout: ondeaCollectionLayout.value,
                  folder: folder,
                  menus: !offline,
                ),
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

class _FolderMenu extends StatelessWidget {
  const _FolderMenu({required this.folder});

  final Map folder;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      popUpAnimationStyle: ondeaMenuAnimation,
      tooltip: strings.moreActions,
      icon: Icon(Icons.more_horiz_rounded, color: colorScheme.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      onSelected: (value) async {
        switch (value) {
          case 'add':
            await showOndeaAddToFolderSheet(context, folder);
          case 'rename':
            await ondeaRenameFolder(context, folder);
          case 'delete':
            final deleted = await ondeaDeleteFolder(context, folder);
            if (deleted && context.mounted) Navigator.of(context).maybePop();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'add',
          child: ListTile(
            leading: const Icon(Icons.playlist_add_rounded),
            title: Text(strings.addPlaylists),
          ),
        ),
        PopupMenuItem(
          value: 'rename',
          child: ListTile(
            leading: const Icon(Icons.drive_file_rename_outline_rounded),
            title: Text(strings.renameFolder),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            leading: Icon(
              Icons.delete_outline_rounded,
              color: colorScheme.error,
            ),
            title: Text(
              strings.deleteFolder,
              style: TextStyle(color: colorScheme.error),
            ),
          ),
        ),
      ],
    );
  }
}

/// Picks playlists of the library (not already in a folder) and moves them
/// into [folder].
Future<void> showOndeaAddToFolderSheet(BuildContext context, Map folder) async {
  final strings = BibliothequeStrings.of(context);
  final inFolders = keysInSomeFolder();
  final candidates = <Map>[
    // Breeze 2.3: smart and followed playlists too.
    ...smartItemsAtRoot(),
    ...getPlaylistsNotInFolders(),
    if (userPlaylists.value.isNotEmpty)
      ...(await getUserPlaylistsNotInFolders()).whereType<Map>(),
    ...getLikedPlaylistItems().where(
      (p) => p['isAlbum'] != true && !inFolders.contains(p['ytid']?.toString()),
    ),
  ];
  if (!context.mounted) return;
  if (candidates.isEmpty) {
    showToast(context, context.l10n!.noPlaylistsAdded);
    return;
  }
  final picked = await showModalBottomSheet<List<Map>>(
    sheetAnimationStyle: ondeaSheetAnimation,
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _AddToFolderSheet(candidates: candidates),
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  for (final playlist in picked) {
    if (isFolderReferenceItem(playlist)) {
      moveItemToFolder(
        playlist['ytid']?.toString() ?? '',
        folder['id']?.toString(),
      );
    } else {
      movePlaylistToFolder(playlist, folder['id']?.toString(), context);
    }
  }
  showToast(context, strings.movedTo(folder['name']?.toString() ?? ''));
}

class _AddToFolderSheet extends StatefulWidget {
  const _AddToFolderSheet({required this.candidates});

  final List<Map> candidates;

  @override
  State<_AddToFolderSheet> createState() => _AddToFolderSheetState();
}

class _AddToFolderSheetState extends State<_AddToFolderSheet> {
  final _picked = <Map>{};

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.addPlaylists,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: _picked.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_picked.toList()),
                    child: Text(strings.playlistCount(_picked.length)),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.candidates.length,
                itemBuilder: (context, i) {
                  final playlist = widget.candidates[i];
                  final selected = _picked.contains(playlist);
                  return CheckboxListTile(
                    value: selected,
                    onChanged: (_) => setState(
                      () => selected
                          ? _picked.remove(playlist)
                          : _picked.add(playlist),
                    ),
                    secondary: SizedBox(
                      width: 44,
                      height: 44,
                      child: ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(8),
                        child: OndeaItemArtwork(playlist),
                      ),
                    ),
                    title: Text(
                      playlist['title']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(ondeaItemSubtitle(context, playlist)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
