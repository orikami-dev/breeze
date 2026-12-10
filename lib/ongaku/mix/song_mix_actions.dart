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

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/bibliotheque/song_selection.dart'
    show OndeaAppSongActions, OndeaSongActions;
import 'package:musify/ongaku/l10n/mix_strings.dart';
import 'package:musify/ongaku/mix/song_mix.dart';
import 'package:musify/ongaku/mix/song_mix_page.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart'
    show ondeaExplorePath;
import 'package:musify/ongaku/navigation/ondea_routes.dart'
    show ondeaExploreNavigatorKey;
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/popup_menu_item.dart';

/// « Créer un mix »: the row of Musify's song menu ([ondeaMixMenuItems],
/// [ondeaHandleMixMenuAction]), of the player's ⋯ menu and of the long
/// press on Home ([ondeaOpenSongMix]); the queue and save buttons of the
/// mix page.

/// Value of the song menu row.
const ondeaCreateMixMenuValue = 'breeze_create_mix';

/// Icon of « Créer un mix » everywhere.
const ondeaCreateMixIcon = Icons.auto_awesome_rounded;

/// Whether a mix can be made from [song]: a song with an id and a title,
/// not a radio.
bool ondeaCanMakeMix(Map song) =>
    (song['ytid']?.toString() ?? '').isNotEmpty &&
    (song['title']?.toString().trim() ?? '').isNotEmpty &&
    song['isLive'] != true;

/// The row for Musify's song menu (`_buildSongMenuItems` in
/// `lib/widgets/song_bar.dart`). Shown offline too: it then says a
/// connection is needed.
List<PopupMenuEntry<String>> ondeaMixMenuItems(
  BuildContext context,
  Map song,
  ColorScheme colorScheme,
) {
  if (!ondeaCanMakeMix(song)) return const [];
  return [
    buildPopupMenuItem<String>(
      value: ondeaCreateMixMenuValue,
      icon: ondeaCreateMixIcon,
      label: MixStrings.of(context).createMix,
      colorScheme: colorScheme,
    ),
  ];
}

/// Handles a value picked in Musify's song menu (`_handleSongMenuAction`):
/// true when it was [ondeaCreateMixMenuValue].
bool ondeaHandleMixMenuAction(BuildContext context, String value, Map song) {
  if (value != ondeaCreateMixMenuValue) return false;
  ondeaOpenSongMix(context, song);
  return true;
}

/// Opens the mix page of [song] in the current tab. From the player (or a
/// sheet over the app), the player closes first. Offline: a short message.
void ondeaOpenSongMix(BuildContext context, Map song) {
  if (!ondeaCanMakeMix(song)) return;
  if (offlineMode.value) {
    showToast(
      context,
      MixStrings.of(context).needsConnection,
      icon: Icons.wifi_off_rounded,
    );
    return;
  }
  HapticFeedback.selectionClick().ignore();
  final seed = Map<String, dynamic>.fromEntries(
    song.entries.map((e) => MapEntry(e.key.toString(), e.value)),
  );
  final route = CupertinoPageRoute<void>(
    builder: (_) => OndeaSongMixPage(seed: seed),
  );
  final navigator = Navigator.of(context);
  final root = Navigator.of(context, rootNavigator: true);
  if (!identical(navigator, root)) {
    unawaited(navigator.push(route));
    return;
  }
  // The player, a sheet or a page above the tabs: back to the tabs, then
  // the page opens in the current one.
  root.popUntil((r) => r.isFirst);
  unawaited((_currentTab() ?? root).push(route));
}

/// The navigator of the tab on screen.
NavigatorState? _currentTab() {
  try {
    final path =
        NavigationManager.router.routeInformationProvider.value.uri.path;
    final key = path.startsWith(NavigationManager.searchPath)
        ? NavigationManager.searchTabNavigatorKey
        : path.startsWith(NavigationManager.libraryPath)
        ? NavigationManager.libraryTabNavigatorKey
        : path.startsWith(ondeaExplorePath)
        ? ondeaExploreNavigatorKey
        : NavigationManager.homeTabNavigatorKey;
    return key.currentState;
  } catch (_) {
    return null;
  }
}

/// The app's player, replaced in tests.
OndeaSongActions songMixQueue = const OndeaAppSongActions();

/// Lire ensuite ([next]) or À la suite: the mix's songs after the current
/// song, or at the end of the queue.
Future<void> ondeaQueueSongMix(
  BuildContext context,
  SongMix mix, {
  required bool next,
}) async {
  final strings = MixStrings.of(context);
  HapticFeedback.lightImpact().ignore();
  try {
    await (next
        ? songMixQueue.playNext(mix.songs)
        : songMixQueue.addToQueue(mix.songs));
    if (context.mounted) {
      showToast(
        context,
        next ? strings.addedNext : strings.addedLater,
        duration: const Duration(seconds: 2),
        icon: Icons.queue_music_rounded,
      );
    }
  } catch (e) {
    logger.log('Breeze mix: queue failed', error: e);
  }
}

/// Writes a user playlist named [name] with [songs]; returns its id, or
/// null. Musify's own functions, so it is an ordinary playlist (Library >
/// Playlists, folders, downloads, backups).
String? saveSongMixPlaylist(
  BuildContext context,
  String name,
  List<Map> songs,
) {
  final (_, id) = createCustomPlaylist(name, null, context);
  addSongsInCustomPlaylist(context, id, [
    for (final song in songs) Map<String, dynamic>.of(_stringKeyed(song)),
  ]);
  final saved = getUserCustomPlaylists().any((p) => p['ytid'] == id);
  return saved ? id : null;
}

Map<String, dynamic> _stringKeyed(Map song) => {
  for (final entry in song.entries) entry.key.toString(): entry.value,
};

/// Longest playlist name kept.
const _maxNameLength = 60;

/// « Enregistrer en playlist »: asks the name (« Mix <titre> »), saves
/// the mix as a playlist, then a short message with « Voir ».
Future<void> ondeaSaveSongMix(BuildContext context, SongMix mix) async {
  final strings = MixStrings.of(context);
  final suggested = strings.playlistName(mix.title);
  final name = await showOndeaDialog<String>(
    context: context,
    builder: (_) => _MixNameDialog(
      initial: suggested.length > _maxNameLength
          ? suggested.substring(0, _maxNameLength).trim()
          : suggested,
    ),
  );
  if (name == null || name.isEmpty || !context.mounted) return;
  String? id;
  try {
    id = saveSongMixPlaylist(context, name, mix.songs);
  } catch (e) {
    logger.log('Breeze mix: save failed', error: e);
  }
  if (!context.mounted) return;
  if (id == null) {
    showToast(context, strings.saveFailed);
    return;
  }
  final playlistId = id;
  HapticFeedback.lightImpact().ignore();
  showToastWithButton(context, strings.saved, strings.view, () {
    if (!context.mounted) return;
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => PlaylistPage(playlistId: playlistId),
      ),
    );
  }, icon: Icons.playlist_add_check_rounded);
}

/// The name of the playlist. It owns its text controller (the dialog
/// still builds while it fades out).
class _MixNameDialog extends StatefulWidget {
  const _MixNameDialog({required this.initial});

  final String initial;

  @override
  State<_MixNameDialog> createState() => _MixNameDialogState();
}

class _MixNameDialogState extends State<_MixNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final strings = MixStrings.of(context);
    return AlertDialog(
      icon: Icon(
        Icons.playlist_add_rounded,
        color: Theme.of(context).colorScheme.primary,
        size: 32,
      ),
      title: Text(strings.saveAsPlaylist),
      content: TextField(
        key: const ValueKey('breeze-mix-name'),
        controller: _controller,
        autofocus: true,
        maxLength: _maxNameLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: strings.name),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          key: const ValueKey('breeze-mix-name-save'),
          onPressed: _submit,
          child: Text(strings.save),
        ),
      ],
    );
  }
}
