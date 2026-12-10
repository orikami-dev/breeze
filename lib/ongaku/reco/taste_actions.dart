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
import 'package:musify/ongaku/filtres/filtres_actions.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/l10n/mix_strings.dart';
import 'package:musify/ongaku/l10n/reco_strings.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/popup_menu_item.dart';
import 'package:musify/widgets/song_artwork.dart';

/// "Moins comme ça" and "Ne plus recommander cet artiste": in Musify's song
/// menu ([ondeaRecoMenuItems] and [ondeaHandleRecoMenuAction]), in the
/// player's menu, and on a long press of a song on Home
/// ([showOndeaTasteActions]).

/// Values of the two menu rows.
const ondeaLessMenuValue = 'ondea_less_like_this';
const ondeaBlockArtistMenuValue = 'ondea_block_artist';

/// The main artist shown for [song] ('' when unknown).
String ondeaMainArtistName(Map song) => songArtists(song).firstOrNull ?? '';

bool _canAct(Map song) {
  final id = song['ytid']?.toString() ?? '';
  return isSignalId(id) && song['isLive'] != true;
}

/// The two rows for Musify's song menu (`_buildSongMenuItems` in
/// `lib/widgets/song_bar.dart`), after "Ajouter à une playlist". Empty for
/// radios.
List<PopupMenuEntry<String>> ondeaRecoMenuItems(
  BuildContext context,
  Map song,
  ColorScheme colorScheme,
) {
  if (!_canAct(song)) return const [];
  final strings = RecoStrings.of(context);
  return [
    buildPopupMenuItem<String>(
      value: ondeaLessMenuValue,
      icon: Icons.thumb_down_alt_outlined,
      label: strings.lessLikeThis,
      colorScheme: colorScheme,
    ),
    // Breeze 2.3: « Ne plus proposer ce titre / cet artiste » (the artist
    // row replaces « Ne plus recommander », same list of artists) and
    // « Radio hors ligne à partir de ce titre » (lib/ongaku/filtres/).
    ...ondeaFiltresMenuItems(context, song, colorScheme),
  ];
}

/// Handles a value picked in Musify's song menu (`_handleSongMenuAction`):
/// true when it was one of [ondeaRecoMenuItems].
bool ondeaHandleRecoMenuAction(BuildContext context, String value, Map song) {
  switch (value) {
    case ondeaLessMenuValue:
      ondeaLessLikeThis(context, song);
      return true;
    case ondeaBlockArtistMenuValue:
      ondeaStopRecommendingArtist(context, song);
      return true;
    default:
      // Breeze 2.3: lib/ongaku/filtres/.
      return ondeaHandleFiltresMenuAction(context, value, song);
  }
}

/// "Moins comme ça", with an undo.
void ondeaLessLikeThis(BuildContext context, Map song) {
  if (!_canAct(song)) return;
  final strings = RecoStrings.of(context);
  final id = song['ytid'].toString();
  HapticFeedback.lightImpact().ignore();
  OndeaReco.lessLikeThis(song);
  showToastWithButton(
    context,
    strings.lessDone,
    strings.undo,
    () => OndeaReco.restoreSong(id),
    icon: Icons.thumb_down_alt_outlined,
  );
}

/// "Ne plus recommander cet artiste", with an undo.
void ondeaStopRecommendingArtist(BuildContext context, Map song) {
  final artist = ondeaMainArtistName(song);
  if (artist.isEmpty) return;
  final strings = RecoStrings.of(context);
  HapticFeedback.lightImpact().ignore();
  OndeaReco.blockArtist(artist);
  showToastWithButton(
    context,
    strings.artistBlocked(artist),
    strings.undo,
    () => OndeaReco.unblockArtist(artistKey(artist)),
    icon: Icons.person_off_outlined,
  );
}

/// A sheet with the song and the two actions (long press on Home).
Future<void> showOndeaTasteActions(BuildContext context, Map song) async {
  if (!_canAct(song)) return;
  HapticFeedback.selectionClick().ignore();
  final strings = RecoStrings.of(context);
  final artist = ondeaMainArtistName(song);
  await showModalBottomSheet<void>(
    sheetAnimationStyle: ondeaSheetAnimation,
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final colorScheme = Theme.of(sheetContext).colorScheme;
      Widget action(
        IconData icon,
        String title,
        String subtitle,
        void Function(BuildContext context, Map song) run,
      ) => ListTile(
        leading: Icon(icon, color: colorScheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: () {
          Navigator.of(sheetContext).pop();
          run(context, song);
        },
      );

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: SongArtworkWidget(
                  metadata: mapToMediaItem(song),
                  size: 48,
                  borderRadius: 8,
                ),
                title: Text(
                  song['title']?.toString() ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: artist.isEmpty
                    ? null
                    : Text(
                        artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              const Divider(height: 1),
              // Breeze 2.1: « Créer un mix » (lib/ongaku/mix/).
              if (ondeaCanMakeMix(song))
                action(
                  ondeaCreateMixIcon,
                  MixStrings.of(context).createMix,
                  MixStrings.of(context).createMixDescription,
                  ondeaOpenSongMix,
                ),
              action(
                Icons.thumb_down_alt_outlined,
                strings.lessLikeThis,
                strings.lessLikeThisDesc,
                ondeaLessLikeThis,
              ),
              // Breeze 2.3: « Ne plus proposer » (lib/ongaku/filtres/).
              action(
                ondeaHideSongIcon,
                FiltresStrings.of(context).hideSong,
                FiltresStrings.of(context).hiddenEntry,
                ondeaHideSong,
              ),
              if (artist.isNotEmpty)
                action(
                  ondeaHideArtistIcon,
                  FiltresStrings.of(context).hideArtist,
                  artist,
                  ondeaHideArtist,
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}
