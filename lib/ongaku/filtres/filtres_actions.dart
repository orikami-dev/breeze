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

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart';
import 'package:musify/ongaku/invite/guest_widgets.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/reco/taste_signals.dart'
    show artistKey, isSignalId, mainArtistKey;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/popup_menu_item.dart';

/// Breeze 2.3: « Ne plus proposer ce titre », « Ne plus proposer cet
/// artiste » and « Radio hors ligne à partir de ce titre », in Musify's
/// song menu (through `ondeaRecoMenuItems`), the player's ⋯ and the long
/// press on Home.

const ondeaHideSongMenuValue = 'ondea_hide_song';
const ondeaHideArtistMenuValue = 'ondea_hide_artist';
const ondeaOfflineRadioMenuValue = 'ondea_offline_radio';

const ondeaHideSongIcon = Icons.block_rounded;
const ondeaHideArtistIcon = Icons.person_off_outlined;
const ondeaOfflineRadioIcon = Icons.wifi_off_rounded;

/// A song the menus can hide (not a radio, a safe id).
bool ondeaCanHide(Map song) =>
    isSignalId(song['ytid']?.toString() ?? '') && song['isLive'] != true;

/// The rows for Musify's song menu.
List<PopupMenuEntry<String>> ondeaFiltresMenuItems(
  BuildContext context,
  Map song,
  ColorScheme colorScheme,
) {
  if (!ondeaCanHide(song)) return const [];
  final strings = FiltresStrings.of(context);
  return [
    if (playsOffline(song))
      buildPopupMenuItem<String>(
        value: ondeaOfflineRadioMenuValue,
        icon: ondeaOfflineRadioIcon,
        label: strings.offlineRadioFrom,
        colorScheme: colorScheme,
      ),
    buildPopupMenuItem<String>(
      value: ondeaHideSongMenuValue,
      icon: ondeaHideSongIcon,
      label: strings.hideSong,
      colorScheme: colorScheme,
    ),
    if (OndeaFiltres.mainArtist(song).isNotEmpty)
      buildPopupMenuItem<String>(
        value: ondeaHideArtistMenuValue,
        icon: ondeaHideArtistIcon,
        label: strings.hideArtist,
        colorScheme: colorScheme,
      ),
  ];
}

/// Handles a value of [ondeaFiltresMenuItems]: true when it was one.
bool ondeaHandleFiltresMenuAction(
  BuildContext context,
  String value,
  Map song,
) {
  switch (value) {
    case ondeaHideSongMenuValue:
      ondeaHideSong(context, song);
      return true;
    case ondeaHideArtistMenuValue:
      ondeaHideArtist(context, song);
      return true;
    case ondeaOfflineRadioMenuValue:
      unawaited(ondeaStartOfflineRadio(context, seed: song));
      return true;
    default:
      return false;
  }
}

void _skipIfPlaying(bool Function(Map current) matches) {
  try {
    final current = audioHandler.currentSong;
    if (current != null && matches(current)) {
      unawaited(audioHandler.skipToNext());
    }
  } catch (_) {}
}

/// « Ne plus proposer ce titre », with an undo. From the player
/// ([fromPlayer]), the song playing is skipped.
void ondeaHideSong(BuildContext context, Map song, {bool fromPlayer = false}) {
  if (!ondeaCanHide(song) || breezeGuestRefuses(context)) return; // 2.5
  final strings = FiltresStrings.of(context);
  final id = song['ytid'].toString();
  final wasHidden = OndeaFiltres.isSongHidden(song);
  HapticFeedback.lightImpact().ignore();
  OndeaFiltres.hideSong(song);
  if (fromPlayer) _skipIfPlaying((current) => current['ytid'] == id);
  if (!context.mounted) return;
  showToastWithButton(context, strings.songHidden, strings.undo, () {
    if (!wasHidden) OndeaFiltres.showSong(id);
  }, icon: ondeaHideSongIcon);
}

/// « Ne plus proposer cet artiste » (the song's main artist), with an
/// undo. From the player, the song playing is skipped.
void ondeaHideArtist(
  BuildContext context,
  Map song, {
  bool fromPlayer = false,
}) {
  final name = OndeaFiltres.mainArtist(song);
  if (name.isEmpty || breezeGuestRefuses(context)) return; // Breeze 2.5
  final strings = FiltresStrings.of(context);
  final key = artistKey(name);
  final wasHidden = OndeaFiltres.isArtistHidden(name);
  HapticFeedback.lightImpact().ignore();
  OndeaFiltres.hideArtist(name);
  if (fromPlayer) _skipIfPlaying((current) => mainArtistKey(current) == key);
  if (!context.mounted) return;
  showToastWithButton(context, strings.artistHidden(name), strings.undo, () {
    if (!wasHidden) OndeaFiltres.showArtist(key);
  }, icon: ondeaHideArtistIcon);
}

/// Starts « Radio hors ligne » ([seed]: « à partir de ce titre »).
Future<void> ondeaStartOfflineRadio(BuildContext context, {Map? seed}) async {
  final strings = FiltresStrings.of(context);
  HapticFeedback.lightImpact().ignore();
  final ok = await OfflineRadio.start(seed: seed);
  if (!ok && context.mounted) {
    showToast(context, strings.offlineRadioEmpty, icon: ondeaOfflineRadioIcon);
  }
}

/// Tap on a song greyed by the explicit filter.
void ondeaExplainLocked(BuildContext context) {
  showToast(
    context,
    FiltresStrings.of(context).explicitLocked,
    icon: Icons.explicit_outlined,
  );
}
