/*
 *     Ondéa — an Apple Music style edition of Musify.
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
import 'package:musify/extensions/l10n.dart';
import 'package:musify/ongaku/bibliotheque/library_filters.dart';
import 'package:musify/ongaku/bibliotheque/playlist_export_sheet.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/l10n/lecture_strings.dart';
import 'package:musify/ongaku/l10n/playlists_strings.dart';
import 'package:musify/ongaku/l10n/transfert_strings.dart';
import 'package:musify/ongaku/layout/adaptive.dart';
import 'package:musify/ongaku/playlists/phrase_page.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/playlists/smart_playlist_page.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/transfert/transfer_progress.dart'
    show ondeaTransferPath;
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/utilities/playlist_utils.dart';

/// Where a folder of playlists opens (Musify's folder route).
String ondeaFolderLocation(Map folder) =>
    '/home/folder/${folder['id']}/${Uri.encodeComponent(folder['name']?.toString() ?? '')}';

/// Opens a folder, playlist, album or artist of the library.
void ondeaOpenLibraryItem(BuildContext context, Map item) {
  // Breeze 2.3: smart playlists open their own page.
  if (isSmartLibraryItem(item)) {
    openSmartPlaylist(context, smartIdOfItem(item));
    return;
  }
  if (PlaylistUtils.isFolder(item)) {
    context.push(ondeaFolderLocation(item));
    return;
  }
  final id = item['ytid']?.toString() ?? '';
  if (id.isEmpty) return;
  if (isArtistPlaylist(item)) {
    context.push(NavigationManager.artistPath(context, id), extra: item);
    return;
  }
  context.push('/home/playlist/$id');
}

/// The folder a playlist is in, if any.
Map? ondeaFolderOf(Map playlist) {
  final id = playlist['ytid']?.toString();
  if (id == null || id.isEmpty) return null;
  // Breeze 2.3: smart and followed playlists sit in folders by reference.
  if (isFolderReferenceItem(playlist)) return folderOfKey(id);
  for (final folder in userPlaylistFolders.value) {
    final playlists = folder['playlists'] as List? ?? const [];
    if (playlists.any((p) => p is Map && p['ytid']?.toString() == id)) {
      return folder;
    }
  }
  return null;
}

/// Whether a playlist belongs to the listener (made here or added from
/// YouTube), so it can go into a folder or be deleted.
bool ondeaIsOwnPlaylist(Map item) =>
    !PlaylistUtils.isFolder(item) &&
    (item['source'] == 'user-created' || item['source'] == 'user-youtube');

/// Second line under a library item.
String ondeaItemSubtitle(BuildContext context, Map item) {
  final l10n = context.l10n!;
  final strings = BibliothequeStrings.of(context);
  if (PlaylistUtils.isFolder(item)) {
    return strings.playlistCount(folderPlaylistCount(item));
  }
  if (isSmartLibraryItem(item)) {
    return PlaylistsStrings.of(context).smartPlaylist;
  }
  if (isArtistPlaylist(item)) return l10n.artist;
  if (item['isAlbum'] == true) {
    return item['artist']?.toString() ?? l10n.album;
  }
  final list = item['list'];
  if (item['source'] == 'user-created' && list is List) {
    return strings.songCount(list.length);
  }
  return l10n.playlist;
}

/// Columns of a grid of covers for the window's width.
int ondeaGridColumns(BuildContext context) => switch (windowSizeOf(context)) {
  WindowSize.compact => 2,
  WindowSize.medium => 3,
  WindowSize.expanded => 4,
  WindowSize.large => 6,
};

/// Section title in the Apple Music style, with an optional chevron and
/// buttons on its right.
class OndeaSectionHeader extends StatelessWidget {
  const OndeaSectionHeader({
    super.key,
    required this.title,
    this.onTap,
    this.trailing,
  });

  final String title;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 22, margin - 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: colorScheme.onSurface,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                        ),
                      ),
                    ),
                    if (onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 28,
                        color: colorScheme.onSurface.withValues(alpha: 0.45),
                      ),
                  ],
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Switches every grid of covers to a list, and back. Remembered.
class OndeaLayoutButton extends StatelessWidget {
  const OndeaLayoutButton({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<OndeaCollectionLayout>(
      valueListenable: ondeaCollectionLayout,
      builder: (context, layout, _) {
        final grid = layout == OndeaCollectionLayout.grid;
        return IconButton(
          tooltip: grid ? strings.layoutList : strings.layoutGrid,
          onPressed: toggleOndeaCollectionLayout,
          icon: AnimatedSwitcher(
            duration: OngakuMotion.quick,
            child: Icon(
              grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
              key: ValueKey(grid),
              color: colorScheme.primary,
            ),
          ),
        );
      },
    );
  }
}

/// "Téléchargés", "Sur le téléphone", "Aimés": one at a time, a second tap
/// clears it.
class OndeaFilterChips extends StatelessWidget {
  const OndeaFilterChips({
    super.key,
    required this.filters,
    required this.selected,
    required this.onSelected,
  });

  final List<OndeaLibraryFilter> filters;
  final OndeaLibraryFilter? selected;
  final ValueChanged<OndeaLibraryFilter?> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Semantics(
      label: strings.filters,
      container: true,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.fromLTRB(margin, 14, margin, 2),
        child: Row(
          children: [
            for (final filter in filters) ...[
              _FilterPill(
                icon: switch (filter) {
                  OndeaLibraryFilter.downloaded =>
                    Icons.arrow_circle_down_rounded,
                  OndeaLibraryFilter.onDevice => Icons.smartphone_rounded,
                  OndeaLibraryFilter.liked => Icons.star_rounded,
                },
                label: switch (filter) {
                  OndeaLibraryFilter.downloaded => strings.filterDownloaded,
                  OndeaLibraryFilter.onDevice => strings.filterOnDevice,
                  OndeaLibraryFilter.liked => strings.filterLiked,
                },
                selected: filter == selected,
                colorScheme: colorScheme,
                onTap: () => onSelected(filter == selected ? null : filter),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.colorScheme,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? colorScheme.onPrimary : colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          curve: OngakuMotion.curve,
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_rounded : icon,
                size: 17,
                color: selected ? foreground : colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Artwork of a library item: a folder shows the covers of its playlists,
/// an artist is round.
class OndeaItemArtwork extends StatelessWidget {
  const OndeaItemArtwork(this.item, {super.key});

  final Map item;

  @override
  Widget build(BuildContext context) {
    if (PlaylistUtils.isFolder(item)) return _FolderMosaic(folder: item);
    if (isSmartLibraryItem(item)) {
      return SmartPlaylistArtwork(id: smartIdOfItem(item));
    }
    final cover = OngakuCoverImage(item['image']?.toString());
    return isArtistPlaylist(item) ? ClipOval(child: cover) : cover;
  }
}

class _FolderMosaic extends StatelessWidget {
  const _FolderMosaic({required this.folder});

  final Map folder;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final images = [
      for (final p in [
        ...folder['playlists'] as List? ?? const [],
        // Breeze 2.3: followed playlists placed in the folder.
        ...extraItemsInFolder(folder['id']?.toString() ?? ''),
      ])
        if (p is Map && (p['image']?.toString() ?? '').isNotEmpty)
          p['image'].toString(),
    ].take(4).toList();
    final tint = colorScheme.primary.withValues(alpha: 0.14);

    Widget cell(int i) => i < images.length
        ? OngakuCoverImage(images[i])
        : ColoredBox(color: tint);

    final body = switch (images.length) {
      0 => ColoredBox(
        color: tint,
        child: LayoutBuilder(
          builder: (context, c) => Icon(
            Icons.folder_rounded,
            size: c.maxWidth * 0.42,
            color: colorScheme.primary,
          ),
        ),
      ),
      1 => cell(0),
      _ => Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: cell(0)),
                const SizedBox(width: 1),
                Expanded(child: cell(1)),
              ],
            ),
          ),
          const SizedBox(height: 1),
          Expanded(
            child: Row(
              children: [
                Expanded(child: cell(2)),
                const SizedBox(width: 1),
                Expanded(child: cell(3)),
              ],
            ),
          ),
        ],
      ),
    };
    if (images.isEmpty) return body;
    return Stack(
      fit: StackFit.expand,
      children: [
        body,
        Positioned(
          right: 6,
          bottom: 6,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: colorScheme.surface.withValues(alpha: 0.9),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.folder_rounded,
              size: 16,
              color: colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Playlists, albums, artists or folders as a grid of covers or as a list,
/// following [ondeaCollectionLayout]. A long press (or ⋯ in the list) opens
/// the item's actions.
class OndeaCollectionSliver extends StatelessWidget {
  const OndeaCollectionSliver({
    super.key,
    required this.items,
    required this.layout,
    this.menus = true,
    this.folder,
  });

  final List<Map> items;
  final OndeaCollectionLayout layout;
  final bool menus;

  /// The folder these playlists are in, for "Remove from Folder".
  final Map? folder;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    if (layout == OndeaCollectionLayout.list) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: margin - 8),
        sliver: SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, i) => _CollectionRow(
            key: ValueKey('row-${_itemKey(items[i])}'),
            item: items[i],
            menus: menus,
          ),
        ),
      );
    }
    final columns = ondeaGridColumns(context);
    final scaler = MediaQuery.textScalerOf(context);
    final text = scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          const gap = 16.0;
          final width =
              (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 14,
              crossAxisSpacing: gap,
              mainAxisExtent: width + 8 + text + 4,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              return GestureDetector(
                key: ValueKey('tile-${_itemKey(item)}'),
                onLongPress: menus
                    ? () => showOndeaItemMenu(context, item, folder: folder)
                    : null,
                child: OngakuSquareTile(
                  artwork: OndeaItemArtwork(item),
                  title: _title(item),
                  subtitle: ondeaItemSubtitle(context, item),
                  onTap: () => ondeaOpenLibraryItem(context, item),
                ),
              );
            },
          );
        },
      ),
    );
  }

  static String _itemKey(Map item) =>
      '${item['id'] ?? item['ytid'] ?? item['title']}';
}

String _title(Map item) =>
    (PlaylistUtils.isFolder(item) ? item['name'] : item['title'])?.toString() ??
    '';

class _CollectionRow extends StatelessWidget {
  const _CollectionRow({super.key, required this.item, required this.menus});

  final Map item;
  final bool menus;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = BibliothequeStrings.of(context);
    final artist = isArtistPlaylist(item);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => ondeaOpenLibraryItem(context, item),
      onLongPress: menus ? () => showOndeaItemMenu(context, item) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 56,
              height: 56,
              child: artist
                  ? OndeaItemArtwork(item)
                  : ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(8),
                      child: OndeaItemArtwork(item),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ondeaItemSubtitle(context, item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: colorScheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
            if (menus)
              IconButton(
                tooltip: strings.moreActions,
                onPressed: () => showOndeaItemMenu(context, item),
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              )
            else
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurface.withValues(alpha: 0.3),
              ),
          ],
        ),
      ),
    );
  }
}

/// Actions of a library item, in a sheet: pin, move to a folder, delete;
/// rename or delete for a folder.
Future<void> showOndeaItemMenu(BuildContext context, Map item, {Map? folder}) {
  final strings = BibliothequeStrings.of(context);
  final l10n = context.l10n!;
  final isFolder = PlaylistUtils.isFolder(item);
  final id = item['ytid']?.toString() ?? '';
  final own = ondeaIsOwnPlaylist(item);
  // Breeze 2.3: smart playlists, and followed playlists into folders.
  final smart = isSmartLibraryItem(item)
      ? smartPlaylistById(smartIdOfItem(item))
      : null;
  final reference = !isFolder && isFolderReferenceItem(item);
  final movable = own || reference;
  final inFolder = folder ?? (movable ? ondeaFolderOf(item) : null);
  final pinned = id.isNotEmpty && isPlaylistPinned(id);
  final liked =
      !isFolder && !own && id.isNotEmpty && isPlaylistAlreadyLiked(id);

  return showOndeaModalSheet<void>(
    context: context,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      final danger = colorScheme.error;
      void close() => Navigator.of(sheetContext).pop();
      Widget tile(
        IconData icon,
        String label,
        VoidCallback onTap, {
        bool destructive = false,
      }) => ListTile(
        leading: Icon(icon, color: destructive ? danger : colorScheme.primary),
        title: Text(
          label,
          style: TextStyle(color: destructive ? danger : null),
        ),
        onTap: () {
          close();
          onTap();
        },
      );

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: SizedBox(
                  width: 48,
                  height: 48,
                  child: ClipRSuperellipse(
                    borderRadius: BorderRadius.circular(8),
                    child: OndeaItemArtwork(item),
                  ),
                ),
                title: Text(
                  _title(item),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(ondeaItemSubtitle(sheetContext, item)),
              ),
              const Divider(height: 1),
              if (isFolder) ...[
                tile(
                  Icons.drive_file_rename_outline_rounded,
                  strings.renameFolder,
                  () => ondeaRenameFolder(context, item),
                ),
                tile(
                  Icons.delete_outline_rounded,
                  strings.deleteFolder,
                  () => ondeaDeleteFolder(context, item),
                  destructive: true,
                ),
              ] else ...[
                if (smart != null) ...[
                  tile(
                    Icons.tune_rounded,
                    PlaylistsStrings.of(sheetContext).editRules,
                    () => editSmartPlaylist(context, smart),
                  ),
                  tile(
                    Icons.ac_unit_rounded,
                    PlaylistsStrings.of(sheetContext).freeze,
                    () => freezeSmartPlaylist(context, smart),
                  ),
                ],
                if (id.isNotEmpty && smart == null)
                  tile(
                    pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
                    pinned ? strings.unpin : strings.pin,
                    () {
                      final now = togglePinnedPlaylist(id, context);
                      if (!now &&
                          !isPlaylistPinned(id) &&
                          pinnedPlaylistIds.value.length >=
                              pinnedPlaylistsLimit) {
                        showToast(context, l10n.pinnedPlaylistsLimit);
                      }
                    },
                  ),
                if (movable)
                  tile(
                    Icons.drive_file_move_outline,
                    PlaylistsStrings.of(sheetContext).moveTo,
                    () => showOndeaMoveToFolderSheet(context, item),
                  ),
                if (movable && inFolder != null)
                  tile(
                    Icons.folder_off_outlined,
                    strings.removeFromFolder,
                    () => reference
                        ? moveItemToFolder(id, null)
                        : movePlaylistToFolder(item, null, context),
                  ),
                // Breeze 2.2: « Exporter » (M3U or CSV), saved mixes too.
                if (own || smart != null)
                  tile(
                    Icons.ios_share_rounded,
                    LectureStrings.of(sheetContext).export,
                    () => showOndeaExportSheet(
                      context,
                      title: _title(item),
                      songs: smart != null
                          ? librarySongMaps(smartPlaylistSongs(smart))
                          : List<Map>.from(
                              (item['list'] as List? ?? const [])
                                  .whereType<Map>(),
                            ),
                    ),
                  ),
                if (liked)
                  tile(
                    Icons.star_outline_rounded,
                    l10n.removeFromLikedPlaylists,
                    () => unawaited(updatePlaylistLikeStatus(id, false)),
                  ),
                if (own)
                  tile(
                    Icons.delete_outline_rounded,
                    strings.deletePlaylist,
                    () => ondeaDeletePlaylist(context, item),
                    destructive: true,
                  ),
                if (smart != null)
                  tile(
                    Icons.delete_outline_rounded,
                    strings.deletePlaylist,
                    () => confirmDeleteSmartPlaylist(context, smart),
                    destructive: true,
                  ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// Asks for a folder name; null when cancelled or empty.
Future<String?> showOndeaFolderNameDialog(
  BuildContext context, {
  String initial = '',
  required String title,
  required String action,
}) async {
  final name = await showOndeaDialog<String>(
    context: context,
    builder: (_) =>
        _FolderNameDialog(initial: initial, title: title, action: action),
  );
  return (name == null || name.isEmpty) ? null : name;
}

/// The folder name dialog. It owns its text controller: disposing it when
/// [showDialog] returns was too early, the dialog still builds while it
/// fades out.
class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({
    required this.initial,
    required this.title,
    required this.action,
  });

  final String initial;
  final String title;
  final String action;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    return AlertDialog(
      icon: Icon(
        Icons.create_new_folder_rounded,
        color: Theme.of(context).colorScheme.primary,
        size: 32,
      ),
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: strings.folderName),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.action)),
      ],
    );
  }
}

/// Creates a folder; returns its id, or null.
Future<String?> ondeaCreateFolder(BuildContext context) async {
  final strings = BibliothequeStrings.of(context);
  final name = await showOndeaFolderNameDialog(
    context,
    title: strings.newFolder,
    action: strings.create,
  );
  if (name == null || !context.mounted) return null;
  final before = userPlaylistFolders.value.length;
  final message = createPlaylistFolder(name, context);
  if (userPlaylistFolders.value.length == before) {
    showToast(context, message);
    return null;
  }
  return userPlaylistFolders.value.last['id']?.toString();
}

Future<void> ondeaRenameFolder(BuildContext context, Map folder) async {
  final strings = BibliothequeStrings.of(context);
  final name = await showOndeaFolderNameDialog(
    context,
    initial: folder['name']?.toString() ?? '',
    title: strings.renameFolder,
    action: strings.rename,
  );
  if (name == null || !context.mounted) return;
  showToast(
    context,
    renamePlaylistFolder(folder['id']?.toString() ?? '', name, context),
  );
}

/// Deletes a folder after asking; its playlists go back to the library.
/// Returns true when deleted.
Future<bool> ondeaDeleteFolder(BuildContext context, Map folder) async {
  final strings = BibliothequeStrings.of(context);
  final ok = await _confirmDestructive(
    context,
    title: strings.deleteFolder,
    body: strings.deleteFolderBody,
    action: strings.delete,
  );
  if (!ok || !context.mounted) return false;
  showToast(
    context,
    deletePlaylistFolder(folder['id']?.toString() ?? '', context),
  );
  return true;
}

/// Deletes one of the listener's playlists after asking.
Future<void> ondeaDeletePlaylist(BuildContext context, Map playlist) async {
  final strings = BibliothequeStrings.of(context);
  final ok = await _confirmDestructive(
    context,
    title: strings.deletePlaylist,
    body: strings.deletePlaylistBody,
    action: strings.delete,
  );
  if (!ok) return;
  final id = playlist['ytid']?.toString() ?? '';
  if (id.isEmpty) return;
  removeUserPlaylistEntry(playlist);
  if (offlinePlaylistService.isPlaylistDownloaded(id)) {
    unawaited(offlinePlaylistService.removeOfflinePlaylist(id));
  }
}

Future<bool> _confirmDestructive(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
}) async {
  final strings = BibliothequeStrings.of(context);
  final result = await showOndeaDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colorScheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(action),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Picks the folder a playlist goes to (or a new one).
Future<void> showOndeaMoveToFolderSheet(
  BuildContext context,
  Map playlist,
) async {
  final strings = BibliothequeStrings.of(context);
  final current = ondeaFolderOf(playlist)?['id'];
  final folders = userPlaylistFolders.value
      .where((f) => f['id'] != current)
      .toList();
  final choice = await showOndeaModalSheet<Object>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  PlaylistsStrings.of(sheetContext).moveTo,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  Icons.create_new_folder_outlined,
                  color: colorScheme.primary,
                ),
                title: Text(strings.newFolder),
                onTap: () => Navigator.of(sheetContext).pop(true),
              ),
              if (folders.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Text(
                    strings.noOtherFolder,
                    style: TextStyle(
                      color: colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              for (final folder in folders)
                ListTile(
                  leading: SizedBox(
                    width: 44,
                    height: 44,
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(8),
                      child: OndeaItemArtwork(folder),
                    ),
                  ),
                  title: Text(folder['name']?.toString() ?? ''),
                  subtitle: Text(ondeaItemSubtitle(sheetContext, folder)),
                  onTap: () => Navigator.of(sheetContext).pop(folder),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;
  String? folderId;
  String? folderName;
  if (choice == true) {
    folderId = await ondeaCreateFolder(context);
    folderName = userPlaylistFolders.value
        .where((f) => f['id']?.toString() == folderId)
        .firstOrNull?['name']
        ?.toString();
  } else if (choice is Map) {
    folderId = choice['id']?.toString();
    folderName = choice['name']?.toString();
  }
  if (folderId == null || !context.mounted) return;
  // Breeze 2.3: smart and followed playlists move by reference.
  if (isFolderReferenceItem(playlist)) {
    moveItemToFolder(playlist['ytid']?.toString() ?? '', folderId);
    showToast(context, strings.movedTo(folderName ?? ''));
    return;
  }
  final message = movePlaylistToFolder(playlist, folderId, context);
  showToast(
    context,
    message == context.l10n!.error
        ? message
        : strings.movedTo(folderName ?? ''),
  );
}

/// "+" of the library: an empty playlist, a playlist from another music app
/// (Breeze 3.2), a smart playlist (Breeze 2.3), a playlist from a phrase
/// (Breeze 2.3) or a new folder.
Future<void> showOndeaAddMenu(BuildContext context) {
  final strings = BibliothequeStrings.of(context);
  final more = PlaylistsStrings.of(context);
  final transfer = TransfertStrings.of(context);
  return showOndeaModalSheet<void>(
    context: context,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      Widget row(
        Key key,
        IconData icon,
        String title,
        String subtitle,
        void Function() onTap,
      ) => ListTile(
        key: key,
        leading: Icon(icon, color: colorScheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: () {
          Navigator.of(sheetContext).pop();
          onTap();
        },
      );
      return SafeArea(
        // Five rows are taller than the sheet on a low screen.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row(
                const ValueKey('breeze-add-empty'),
                Icons.playlist_add_rounded,
                more.emptyPlaylist,
                more.emptyPlaylistBody,
                () => showCreatePlaylistDialog(context),
              ),
              row(
                const ValueKey('breeze-add-import'),
                Icons.download_rounded,
                transfer.title,
                transfer.addMenuBody,
                () => context.push(ondeaTransferPath),
              ),
              row(
                const ValueKey('breeze-add-smart'),
                smartPlaylistIcon,
                more.smartPlaylist,
                more.smartPlaylistBody,
                () => createSmartPlaylist(context),
              ),
              row(
                const ValueKey('breeze-add-phrase'),
                Icons.auto_awesome_rounded,
                more.fromPhrase,
                more.fromPhraseBody,
                () => openPhrasePlaylist(context),
              ),
              row(
                const ValueKey('breeze-add-folder'),
                Icons.create_new_folder_outlined,
                strings.newFolder,
                more.newFolderBody,
                () => ondeaCreateFolder(context),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// A centred message for an empty list, with an optional button.
///
/// Breeze 3.1: the one empty state of the app (Fichiers du téléphone, Tous
/// les titres, Réveil, the searches, a page not found, « Diffuser » use it
/// too). [secondaryAction] is a second button under the first;
/// [onActionFrom] gets the button's context (a menu opened next to it).
class OndeaEmptyMessage extends StatelessWidget {
  const OndeaEmptyMessage({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
    this.onAction,
    this.onActionFrom,
    this.secondaryAction,
    this.onSecondaryAction,
  });

  final IconData icon;
  final String title;
  final String? body;
  final String? action;
  final VoidCallback? onAction;
  final ValueChanged<BuildContext>? onActionFrom;
  final String? secondaryAction;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 40, margin, 24),
      child: Column(
        children: [
          Icon(
            icon,
            size: 52,
            color: colorScheme.primary.withValues(alpha: .8),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.35,
                color: colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
          if (action != null && (onAction != null || onActionFrom != null)) ...[
            const SizedBox(height: 16),
            Builder(
              builder: (button) => FilledButton.tonal(
                onPressed: onActionFrom != null
                    ? () => onActionFrom!(button)
                    : onAction,
                child: Text(action!, textAlign: TextAlign.center),
              ),
            ),
          ],
          if (secondaryAction != null && onSecondaryAction != null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: onSecondaryAction,
              child: Text(secondaryAction!, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}
