/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart'
    show CatalogueBadge, openCatalogueLink;
import 'package:musify/ongaku/catalogues/soundcloud_source.dart'
    show soundCloudSourceId;
import 'package:musify/ongaku/credits/credits_sheet.dart';
import 'package:musify/ongaku/filtres/explicit_badge.dart';
import 'package:musify/ongaku/filtres/filtres_actions.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/l10n/credits_strings.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/l10n/harmonie_strings.dart';
import 'package:musify/ongaku/l10n/mix_strings.dart';
import 'package:musify/ongaku/l10n/tags_strings.dart';
import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart';
import 'package:musify/ongaku/navigation/ondea_links.dart';
import 'package:musify/ongaku/reco/taste_actions.dart';
import 'package:musify/ongaku/reco/taste_signals.dart' show isSignalId;
import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaDisplayArtist, ondeaDisplayTitle;
import 'package:musify/ongaku/tags/tag_editor_page.dart';
import 'package:musify/ongaku/widgets/swipe_to_like.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/utilities/playlist_dialogs.dart';
import 'package:musify/widgets/song_artwork.dart';

/// Breeze 2.3 « harmonie »: the one menu of a song, everywhere (⋯ of a
/// song row, long press on Home, catalogue songs). A glass
/// sheet in the look of the player's menus, in the colours of the song's
/// artwork: the song, its main actions as chips, the others as rows. A
/// popover of bounded width on wide screens.

/// The values of the menu. Musify's own (`_handleSongMenuAction` in
/// `lib/widgets/song_bar.dart`) keep their names, so a song row hands its
/// popup entries over as they are.
abstract final class OndeaSongAction {
  static const playNext = 'play_next';
  static const goToArtist = 'go_to_artist';
  static const addToQueue = 'add_to_queue';
  static const like = 'like';
  static const rename = 'rename';
  static const remove = 'remove';
  static const addToPlaylist = 'add_to_playlist';
  static const removeFromRecents = 'remove_from_recents';
  static const offline = 'offline';
  static const createMix = ondeaCreateMixMenuValue;
  static const lessLikeThis = ondeaLessMenuValue;
  static const offlineRadio = ondeaOfflineRadioMenuValue;
  static const hideSong = ondeaHideSongMenuValue;
  static const hideArtist = ondeaHideArtistMenuValue;

  // Breeze's own rows, handled by the menu itself.
  static const goToAlbum = 'ondea_go_to_album';
  static const catalogueSite = 'ondea_catalogue_site';
  static const catalogueLicense = 'ondea_catalogue_license';
  // Breeze 2.4: « Crédits » (lib/ongaku/credits/).
  static const credits = 'ondea_credits';
  // Breeze 2.5: « Modifier les infos » of a phone file (lib/ongaku/tags/).
  static const editTags = 'breeze_edit_tags';

  /// The main actions, shown as chips, in this order.
  static const chips = [
    playNext,
    addToQueue,
    like,
    offline,
    addToPlaylist,
    createMix,
  ];

  /// The other actions, shown as rows, in this order.
  static const rows = [
    goToArtist,
    goToAlbum,
    credits,
    editTags,
    rename,
    remove,
    removeFromRecents,
    catalogueSite,
    catalogueLicense,
    offlineRadio,
    lessLikeThis,
    hideSong,
    hideArtist,
  ];
}

/// What the list a song is shown in adds to its menu (Musify's song row
/// has the same switches).
@immutable
class OndeaSongMenuContext {
  const OndeaSongMenuContext({
    this.showQueueActions = true,
    this.isRecentSong = false,
    this.canRename = false,
    this.canRemove = false,
  });

  /// « Lire ensuite » and « Ajouter à la file ».
  final bool showQueueActions;

  /// The history: « Retirer de l'historique ».
  final bool isRecentSong;

  /// The liked songs and the user's playlists: « Renommer ».
  final bool canRename;

  /// A user's playlist: « Retirer de la playlist ».
  final bool canRemove;
}

/// The values the menu of [song] offers, as Musify's popup decided them
/// (`_buildSongMenuItems`), then Breeze's rows. Pure: [offline] is the
/// offline mode, [downloaded] whether the song is saved on the phone.
List<String> ondeaSongMenuValues(
  Map song, {
  required bool offline,
  required bool downloaded,
  OndeaSongMenuContext context = const OndeaSongMenuContext(),
  bool playsOffline = false,
}) {
  final id = song['ytid']?.toString() ?? '';
  final artist = song['artist']?.toString().trim() ?? '';
  final live = song['isLive'] == true;
  final signal = isSignalId(id) && !live;
  return [
    if (context.showQueueActions) OndeaSongAction.playNext,
    if (!offline && artist.isNotEmpty) OndeaSongAction.goToArtist,
    if (context.showQueueActions) OndeaSongAction.addToQueue,
    if (!offline) OndeaSongAction.like,
    if (context.canRename) OndeaSongAction.rename,
    if (context.canRemove) OndeaSongAction.remove,
    if (!offline) OndeaSongAction.addToPlaylist,
    if (context.isRecentSong) OndeaSongAction.removeFromRecents,
    // Songs of another source (server, catalogue) and phone files can't
    // be downloaded.
    if ((!offline || downloaded) && !isNotYoutubeSongId(id))
      OndeaSongAction.offline,
    if (ondeaCanMakeMix(song)) OndeaSongAction.createMix,
    if (signal) OndeaSongAction.lessLikeThis,
    if (signal && playsOffline) OndeaSongAction.offlineRadio,
    if (signal) OndeaSongAction.hideSong,
    if (signal && _mainArtist(song).isNotEmpty) OndeaSongAction.hideArtist,
    ...ondeaSongMenuExtras(song, offline: offline),
  ];
}

String _mainArtist(Map song) {
  try {
    return OndeaFiltres.mainArtist(song);
  } catch (_) {
    return song['artist']?.toString().trim() ?? '';
  }
}

/// Breeze 3.2: a song played from SoundCloud, with its page there.
bool _onSoundCloud(Map song) =>
    song['source'] == soundCloudSourceId &&
    (song['sourceUrl']?.toString() ?? '').startsWith('https://soundcloud.com/');

/// Breeze's rows that Musify's popup does not have: the album of a
/// catalogue song (online), the page and licence of a free catalogue's.
List<String> ondeaSongMenuExtras(Map song, {required bool offline}) {
  final id = song['ytid']?.toString() ?? '';
  final artist = song['artist']?.toString().trim() ?? '';
  final catalogue = FreeCatalogue.byId(song['source']);
  final license = song['license']?.toString() ?? '';
  return [
    if (!offline &&
        id.isNotEmpty &&
        artist.isNotEmpty &&
        song['isLive'] != true &&
        song['isLocal'] != true &&
        !isNotYoutubeSongId(id))
      OndeaSongAction.goToAlbum,
    if (song['isLive'] != true && (song['title']?.toString() ?? '').isNotEmpty)
      OndeaSongAction.credits,
    if (tagEditorAccepts(song)) OndeaSongAction.editTags,
    if (catalogue != null || _onSoundCloud(song)) OndeaSongAction.catalogueSite,
    if (catalogue != null && license.isNotEmpty)
      OndeaSongAction.catalogueLicense,
  ];
}

/// How a value shows: its icon, its whole label and, for a chip, a short
/// one and whether it is on.
@immutable
class OndeaSongMenuItem {
  const OndeaSongMenuItem({
    required this.value,
    required this.icon,
    required this.label,
    this.short,
    this.selected = false,
    this.destructive = false,
    this.custom,
  });

  final String value;
  final IconData icon;
  final String label;
  final String? short;
  final bool selected;
  final bool destructive;

  /// An entry Breeze does not know (a new one from Musify): shown as it
  /// was built.
  final Widget? custom;

  bool get isChip => OndeaSongAction.chips.contains(value);
}

/// The look of [value] for [song].
OndeaSongMenuItem ondeaSongMenuItem(
  BuildContext context,
  String value,
  Map song, {
  required bool liked,
  required bool downloaded,
  Widget? custom,
}) {
  final s = HarmonieStrings.of(context);
  OndeaSongMenuItem item(
    IconData icon,
    String label, {
    String? short,
    bool selected = false,
    bool destructive = false,
  }) => OndeaSongMenuItem(
    value: value,
    icon: icon,
    label: label,
    short: short,
    selected: selected,
    destructive: destructive,
  );
  switch (value) {
    case OndeaSongAction.playNext:
      return item(Icons.playlist_play_rounded, s.playNext);
    case OndeaSongAction.addToQueue:
      return item(Icons.queue_music_rounded, s.addToQueue, short: s.queue);
    case OndeaSongAction.like:
      return item(
        liked ? Icons.star_rounded : Icons.star_border_rounded,
        liked ? s.removeFromFavourites : s.addToFavourites,
        short: s.favourite,
        selected: liked,
      );
    case OndeaSongAction.offline:
      return item(
        downloaded
            ? Icons.download_done_rounded
            : Icons.arrow_circle_down_rounded,
        downloaded ? s.removeDownload : s.download,
        short: downloaded ? s.downloaded : s.download,
        selected: downloaded,
      );
    case OndeaSongAction.addToPlaylist:
      return item(
        Icons.playlist_add_rounded,
        s.addToPlaylist,
        short: s.playlist,
      );
    case OndeaSongAction.createMix:
      return item(
        ondeaCreateMixIcon,
        MixStrings.of(context).createMix,
        short: s.createMix,
      );
    case OndeaSongAction.goToArtist:
      return item(Icons.person_rounded, s.goToArtist);
    case OndeaSongAction.goToAlbum:
      return item(Icons.album_rounded, s.goToAlbum);
    case OndeaSongAction.credits:
      return item(ondeaCreditsIcon, CreditsStrings.of(context).credits);
    case OndeaSongAction.editTags:
      return item(Icons.edit_note_rounded, TagsStrings.of(context).editInfo);
    case OndeaSongAction.rename:
      return item(Icons.edit_rounded, s.rename);
    case OndeaSongAction.remove:
      return item(
        Icons.remove_circle_outline_rounded,
        s.removeFromPlaylist,
        destructive: true,
      );
    case OndeaSongAction.removeFromRecents:
      return item(
        Icons.history_toggle_off_rounded,
        s.removeFromHistory,
        destructive: true,
      );
    case OndeaSongAction.catalogueSite:
      final catalogue = FreeCatalogue.byId(song['source']);
      return item(
        Icons.open_in_new_rounded,
        CatalogueStrings.of(
          context,
        ).seeOn(catalogue?.label ?? (_onSoundCloud(song) ? 'SoundCloud' : '')),
      );
    case OndeaSongAction.catalogueLicense:
      return item(
        Icons.copyright_rounded,
        CatalogueStrings.of(context).license,
      );
    case OndeaSongAction.offlineRadio:
      return item(
        ondeaOfflineRadioIcon,
        FiltresStrings.of(context).offlineRadioFrom,
      );
    case OndeaSongAction.lessLikeThis:
      return item(Icons.thumb_down_alt_outlined, s.lessLikeThis);
    case OndeaSongAction.hideSong:
      return item(ondeaHideSongIcon, FiltresStrings.of(context).hideSong);
    case OndeaSongAction.hideArtist:
      return item(ondeaHideArtistIcon, FiltresStrings.of(context).hideArtist);
  }
  return OndeaSongMenuItem(
    value: value,
    icon: Icons.more_horiz_rounded,
    label: value,
    custom: custom,
  );
}

/// [values] as the menu shows them: the chips, then the rows, each in the
/// menu's own order; values Breeze does not know go last.
({List<String> chips, List<String> rows}) ondeaSongMenuLayout(
  Iterable<String> values,
) {
  final set = values.toSet();
  return (
    chips: [
      for (final v in OndeaSongAction.chips)
        if (set.contains(v)) v,
    ],
    rows: [
      for (final v in OndeaSongAction.rows)
        if (set.contains(v)) v,
      for (final v in values)
        if (!OndeaSongAction.chips.contains(v) &&
            !OndeaSongAction.rows.contains(v))
          v,
    ],
  );
}

/// Opens the menu of [song] and runs what is picked.
///
/// [values]: what the menu offers; by default what a plain list offers
/// ([ondeaSongMenuValues] with [menu]). [onSelected] runs a picked value;
/// by default [ondeaRunSongAction]. Breeze's own rows (album, catalogue)
/// are always run here. [anchor]: the button, for the popover of wide
/// screens. [custom]: the widgets of values Breeze does not know.
Future<void> showOndeaSongMenu(
  BuildContext context,
  Map song, {
  BuildContext? anchor,
  List<String>? values,
  OndeaSongMenuContext menu = const OndeaSongMenuContext(),
  FutureOr<void> Function(String value)? onSelected,
  Map<String, Widget> custom = const {},
}) async {
  final id = song['ytid']?.toString() ?? '';
  final downloaded = id.isNotEmpty && _safe(() => isSongAlreadyOffline(id));
  final liked = id.isNotEmpty && _safe(() => isSongAlreadyLiked(id));
  final offline = offlineMode.value;
  final all = <String>[
    ...values ??
        ondeaSongMenuValues(
          song,
          offline: offline,
          downloaded: downloaded,
          context: menu,
          playsOffline: _safe(() => playsOffline(song)),
        ),
  ];
  // A song row gives Musify's values: Breeze's rows come on top, and a
  // phone file has nothing to download (Musify's popup offered it, and the
  // download then failed).
  if (values != null) {
    if (ondeaSongIsLocal(song)) all.remove(OndeaSongAction.offline);
    for (final extra in ondeaSongMenuExtras(song, offline: offline)) {
      if (!all.contains(extra)) all.add(extra);
    }
  }
  if (all.isEmpty) return;
  HapticFeedback.selectionClick().ignore();
  final tint = ondeaArtworkTint(_artUri(song));
  final picked = await showOndeaGlassSheet<String>(
    context,
    anchor: anchor,
    tint: tint,
    builder: (sheet) => OndeaSongMenu(
      song: song,
      values: all,
      liked: liked,
      downloaded: downloaded,
      custom: custom,
      onPicked: (value) => Navigator.of(sheet).pop(value),
    ),
  );
  // After the sheet's closing animation has read it for the last time.
  Future<void>.delayed(const Duration(seconds: 1), tint.dispose).ignore();
  if (picked == null || !context.mounted) return;
  switch (picked) {
    case OndeaSongAction.goToAlbum:
      _openAlbum(context, song);
    case OndeaSongAction.credits:
      await showOndeaCredits(context, song, anchor: anchor);
    case OndeaSongAction.editTags:
      await openTagEditor(context, [song]);
    case OndeaSongAction.catalogueSite:
      openCatalogueLink(
        song['sourceUrl']?.toString() ??
            FreeCatalogue.byId(song['source'])?.homepage,
      );
    case OndeaSongAction.catalogueLicense:
      openCatalogueLink(song['license']?.toString());
    default:
      await (onSelected ?? (v) => ondeaRunSongAction(context, v, song))(picked);
  }
}

bool _safe(bool Function() read) {
  try {
    return read();
  } catch (_) {
    return false;
  }
}

/// The artwork whose colours tint the menu: the saved or local file, else
/// the small web image (the one lists already loaded).
Uri? _artUri(Map song) {
  for (final key in ['artworkPath', 'artWorkPath']) {
    final path = song[key]?.toString() ?? '';
    if (path.startsWith('/')) return Uri.file(path);
  }
  for (final key in ['lowResImage', 'image', 'highResImage']) {
    final url = song[key]?.toString() ?? '';
    if (url.startsWith('https://')) return Uri.tryParse(url);
  }
  return null;
}

void _openAlbum(BuildContext context, Map song) {
  final strings = HarmonieStrings.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  unawaited(
    ondeaOpenAlbum(
      context,
      mapToMediaItem(song),
      onSearching: () =>
          showToast(context, strings.findingAlbum, icon: Icons.album_rounded),
      onNotFound: () {
        if (messenger != null && context.mounted) {
          showToast(
            context,
            strings.albumNotFound,
            icon: Icons.search_off_rounded,
          );
        }
      },
    ),
  );
}

/// Runs a value of the menu for [song], the way Musify's song row does
/// (`_handleSongMenuAction`): for the menus opened from elsewhere (Home,
/// catalogues).
Future<void> ondeaRunSongAction(
  BuildContext context,
  String value,
  Map song,
) async {
  if (ondeaHandleRecoMenuAction(context, value, song)) return;
  if (ondeaHandleMixMenuAction(context, value, song)) return;
  final strings = HarmonieStrings.of(context);
  final id = song['ytid']?.toString() ?? '';
  try {
    switch (value) {
      case OndeaSongAction.playNext:
        await audioHandler.playNext(song);
        if (context.mounted) _toast(context, strings.songAdded);
      case OndeaSongAction.addToQueue:
        await audioHandler.addToQueue(song);
        if (context.mounted) _toast(context, strings.songAdded);
      case OndeaSongAction.goToArtist:
        final artist = song['artist']?.toString().trim() ?? '';
        if (artist.isEmpty) return;
        unawaited(
          context.push(
            '${NavigationManager.searchPath}/artist/'
            '${Uri.encodeComponent(artist)}',
            extra: {'title': artist, 'ytid': artist},
          ),
        );
      case OndeaSongAction.like:
        await ongakuToggleLike(context, song);
      case OndeaSongAction.addToPlaylist:
        showAddToPlaylistDialog(context, song: song);
      case OndeaSongAction.removeFromRecents:
        await removeFromRecentlyPlayed(id);
      case OndeaSongAction.offline:
        if (isSongAlreadyOffline(id)) {
          final ok = await OfflinePlaylistService()
              .removeSongFromOfflineAndResync(id);
          if (ok && context.mounted) _toast(context, strings.downloadRemoved);
        } else {
          final ok = await makeSongOffline(song);
          if (context.mounted) {
            _toast(context, ok ? strings.downloadDone : strings.error);
          }
        }
    }
  } catch (e) {
    logger.log('Breeze: song menu action', error: e);
    if (context.mounted) _toast(context, strings.error);
  }
}

void _toast(BuildContext context, String text) =>
    showToast(context, text, duration: const Duration(seconds: 1));

/// The content of the menu: the song, its chips, its rows.
class OndeaSongMenu extends StatelessWidget {
  const OndeaSongMenu({
    super.key,
    required this.song,
    required this.values,
    required this.onPicked,
    this.liked = false,
    this.downloaded = false,
    this.custom = const {},
    this.artwork,
  });

  final Map song;
  final List<String> values;
  final ValueChanged<String> onPicked;
  final bool liked;
  final bool downloaded;
  final Map<String, Widget> custom;

  /// The artwork of the header; the song's by default.
  final Widget? artwork;

  @override
  Widget build(BuildContext context) {
    final layout = ondeaSongMenuLayout(values);
    OndeaSongMenuItem look(String value) => ondeaSongMenuItem(
      context,
      value,
      song,
      liked: liked,
      downloaded: downloaded,
      custom: custom[value],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSongMenuHeader(song: song, artwork: artwork),
        if (layout.chips.isNotEmpty) ...[
          const SizedBox(height: 12),
          OndeaChipGrid(
            children: [
              for (final item in layout.chips.map(look))
                OndeaActionChip(
                  key: ValueKey('song-menu-${item.value}'),
                  icon: item.icon,
                  label: item.short ?? item.label,
                  semanticLabel: item.label,
                  selected: item.selected,
                  onTap: () => onPicked(item.value),
                ),
            ],
          ),
        ],
        if (layout.rows.isNotEmpty) ...[
          const SizedBox(height: 8),
          OndeaMenuList(
            children: [
              for (final item in layout.rows.map(look))
                if (item.custom != null)
                  InkWell(
                    key: ValueKey('song-menu-${item.value}'),
                    onTap: () => onPicked(item.value),
                    borderRadius: BorderRadius.circular(12),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 7,
                        ),
                        child: IgnorePointer(child: item.custom),
                      ),
                    ),
                  )
                else
                  OndeaMenuRow(
                    key: ValueKey('song-menu-${item.value}'),
                    icon: item.icon,
                    label: item.label,
                    destructive: item.destructive,
                    onTap: () => onPicked(item.value),
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The song at the top of its menu: small artwork, title, artist.
class OndeaSongMenuHeader extends StatelessWidget {
  const OndeaSongMenuHeader({super.key, required this.song, this.artwork});

  final Map song;
  final Widget? artwork;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final rawTitle = song['title']?.toString() ?? '';
    final rawArtist = song['artist']?.toString() ?? '';
    final title = ondeaDisplayTitle(rawTitle, rawArtist);
    final artist = ondeaDisplayArtist(rawArtist, rawTitle).trim();
    final catalogue = FreeCatalogue.byId(song['source']);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            SizedBox.square(dimension: 48, child: artwork ?? _artwork(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      color: colorScheme.onSurface,
                      fontSize: 16,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (artist.isNotEmpty)
                    Row(
                      children: [
                        ...ondeaExplicitMark(song),
                        Flexible(
                          child: Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.66,
                              ),
                              fontSize: 13.5,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (catalogue != null) ...[
              const SizedBox(width: 8),
              CatalogueBadge(catalogue),
            ],
          ],
        ),
      ),
    );
  }

  Widget _artwork(BuildContext context) {
    final placeholder = DecoratedBox(
      decoration: ShapeDecoration(
        color: ondeaGlassFill(context),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      child: Icon(
        Icons.music_note_rounded,
        size: 22,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
      ),
    );
    final hasImage =
        _artUri(song) != null ||
        (song['highResImage']?.toString() ?? '').startsWith('http');
    if (!hasImage) return placeholder;
    try {
      return SongArtworkWidget(
        metadata: mapToMediaItem(song),
        size: 48,
        borderRadius: 10,
      );
    } catch (_) {
      return placeholder;
    }
  }
}

/// The ⋯ of a song row: Musify's popup entries ([itemBuilder]) in the
/// glass menu. A drop-in for `OverflowMenuButton<String>` in
/// `lib/widgets/song_bar.dart`: the row keeps deciding what its menu
/// offers and running it ([onSelected]).
class OndeaSongMenuButton extends StatelessWidget {
  const OndeaSongMenuButton({
    super.key,
    required this.song,
    required this.itemBuilder,
    required this.onSelected,
  });

  final Object? song;
  final List<PopupMenuEntry<String>> Function(BuildContext context) itemBuilder;
  final FutureOr<void> Function(String value) onSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      padding: EdgeInsets.zero,
      tooltip: HarmonieStrings.of(context).moreActions,
      // « ⋯ », as on the player, the folders and the episodes.
      icon: Icon(
        Icons.more_horiz_rounded,
        size: 24,
        color: colorScheme.onSurfaceVariant,
      ),
      onPressed: () => _open(context),
    );
  }

  void _open(BuildContext context) {
    final song = this.song;
    final values = <String>[];
    final custom = <String, Widget>{};
    for (final entry in itemBuilder(context)) {
      if (entry is! PopupMenuItem<String>) continue;
      final value = entry.value;
      if (value == null || values.contains(value)) continue;
      values.add(value);
      final child = entry.child;
      if (child != null &&
          !OndeaSongAction.chips.contains(value) &&
          !OndeaSongAction.rows.contains(value)) {
        custom[value] = child;
      }
    }
    unawaited(
      showOndeaSongMenu(
        context,
        song is Map ? song : const {},
        anchor: context,
        values: values,
        custom: custom,
        onSelected: onSelected,
      ),
    );
  }
}

/// Whether [song] is a file of the phone (its menu has no download).
bool ondeaSongIsLocal(Map song) =>
    song['isLocal'] == true || isLocalSongId(song['ytid']);
