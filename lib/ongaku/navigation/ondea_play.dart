/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/utilities/flutter_toast.dart';

/// Replaces the queue with [songs] and plays from the first one. A
/// [shuffle]d copy keeps the player's own shuffle setting untouched.
Future<void> ondeaPlaySongs(
  BuildContext context,
  List<Map> songs, {
  bool shuffle = false,
}) async {
  final list = [
    for (final song in songs)
      if ((song['ytid']?.toString() ?? '').isNotEmpty) song,
  ];
  if (shuffle) list.shuffle();
  if (list.isEmpty) {
    showToast(context, context.l10n!.error);
    return;
  }
  await HapticFeedback.lightImpact();
  try {
    await audioHandler.addPlaylistToQueue(list, replace: true, startIndex: 0);
  } catch (_) {
    if (context.mounted) showToast(context, context.l10n!.error);
  }
}

/// Plays the liked songs and the local files, shuffled (Home's mix).
Future<void> ondeaPlayShuffleMix(BuildContext context) async {
  final seen = <String>{};
  // Breeze 2.3: a mix the app makes: « Ne plus proposer » applies.
  final songs = OndeaFiltres.proposals(<Map>[
    for (final song in [...userLikedSongsList.value, ...localSongs.value])
      if (song is Map && seen.add(song['ytid']?.toString() ?? '')) song,
  ]);
  if (songs.isEmpty) {
    showToast(context, NavigationStrings.of(context).nothingToMix);
    return;
  }
  await ondeaPlaySongs(context, songs, shuffle: true);
}
