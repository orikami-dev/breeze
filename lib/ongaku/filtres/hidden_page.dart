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
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/filtres/filtres_actions.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show PushPageBuilder;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

/// Path of « Titres et artistes masqués », under the settings.
const ondeaHiddenPath = '/settings/hidden';

/// Settings > Titres et artistes masqués. Goes in the settings branch's
/// routes.
List<GoRoute> ondeaFiltresRoutes(PushPageBuilder pushPage) => [
  GoRoute(
    path: 'hidden',
    pageBuilder: (context, state) =>
        pushPage(child: const OndeaHiddenPage(), state: state),
  ),
];

/// Réglages > Lecture: the row that opens [OndeaHiddenPage].
Widget ondeaHiddenSettingsEntry(BuildContext context) =>
    const _HiddenSettingsEntry();

List<String> ondeaHiddenSettingsTerms(BuildContext context) {
  final strings = FiltresStrings.of(context);
  return [
    strings.hiddenTitle,
    strings.hiddenEntry,
    strings.hideSong,
    strings.hideArtist,
    'masqué',
    'hidden',
    'block',
    'bloquer',
  ];
}

/// Réglages > Lecture: « Masquer les titres explicites ».
Widget ondeaExplicitSettingsEntry(BuildContext context) =>
    const _ExplicitSettingsEntry();

List<String> ondeaExplicitSettingsTerms(BuildContext context) {
  final strings = FiltresStrings.of(context);
  return [
    strings.explicitTitle,
    strings.explicitDesc,
    'explicite',
    'explicit',
    'parental',
    'enfants',
  ];
}

class _HiddenSettingsEntry extends StatelessWidget {
  const _HiddenSettingsEntry();

  @override
  Widget build(BuildContext context) {
    final strings = FiltresStrings.of(context);
    return OngakuSettingsRow(
      title: strings.hiddenTitle,
      icon: ondeaHideSongIcon,
      description: strings.hiddenEntry,
      onTap: () => context.push(ondeaHiddenPath),
    );
  }
}

class _ExplicitSettingsEntry extends StatelessWidget {
  const _ExplicitSettingsEntry();

  @override
  Widget build(BuildContext context) {
    final strings = FiltresStrings.of(context);
    return ListenableBuilder(
      listenable: OndeaFiltres.store,
      builder: (context, _) => OngakuSettingsRow(
        title: strings.explicitTitle,
        icon: Icons.explicit_outlined,
        description: strings.explicitDesc,
        trailing: Switch(
          key: const ValueKey('ondea-hide-explicit'),
          value: OndeaFiltres.hideExplicit,
          onChanged: (value) {
            HapticFeedback.selectionClick().ignore();
            OndeaFiltres.hideExplicit = value;
          },
        ),
      ),
    );
  }
}

/// « Titres et artistes masqués »: every song and artist set to « Ne plus
/// proposer », newest first; « Afficher » puts one back in one tap.
class OndeaHiddenPage extends StatelessWidget {
  const OndeaHiddenPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = FiltresStrings.of(context);
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: ListenableBuilder(
        listenable: OndeaFiltres.changes,
        builder: (context, _) {
          final songs = OndeaFiltres.store.songs.values
              .toList()
              .reversed
              .toList();
          final artists = OndeaFiltres.hiddenArtists();
          Widget show(String label, VoidCallback onTap) => TextButton(
            key: ValueKey('ondea-show-$label'),
            onPressed: () {
              HapticFeedback.selectionClick().ignore();
              onTap();
              showToast(context, strings.shownAgain);
            },
            child: Text(strings.show),
          );
          return CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: strings.hiddenTitle,
                  showBack: true,
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                            child: Text(
                              strings.hiddenInfo,
                              style: TextStyle(
                                fontSize: 14,
                                color: colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ),
                          if (songs.isEmpty && artists.isEmpty)
                            OngakuSettingsGroup(
                              title: '',
                              tint: const Color(0xFF8E8E93),
                              children: [
                                OngakuSettingsRow(
                                  key: const ValueKey('ondea-hidden-empty'),
                                  title: strings.nothingHidden,
                                  icon: Icons.check_circle_outline_rounded,
                                ),
                              ],
                            ),
                          if (artists.isNotEmpty)
                            OngakuSettingsGroup(
                              title: strings.artists,
                              tint: const Color(0xFF8E8E93),
                              children: [
                                for (final (key, name) in artists)
                                  OngakuSettingsRow(
                                    key: ValueKey('ondea-hidden-artist-$key'),
                                    title: name,
                                    icon: ondeaHideArtistIcon,
                                    trailing: show(
                                      'artist-$key',
                                      () => OndeaFiltres.showArtist(key),
                                    ),
                                  ),
                              ],
                            ),
                          if (songs.isNotEmpty)
                            OngakuSettingsGroup(
                              title: strings.songs,
                              tint: const Color(0xFF8E8E93),
                              children: [
                                for (final song in songs)
                                  OngakuSettingsRow(
                                    key: ValueKey(
                                      'ondea-hidden-song-${song.id}',
                                    ),
                                    title: song.title.isEmpty
                                        ? song.id
                                        : song.title,
                                    description: song.artist.isEmpty
                                        ? null
                                        : song.artist,
                                    icon: ondeaHideSongIcon,
                                    textColor: colorScheme.onSurface,
                                    trailing: show(
                                      'song-${song.id}',
                                      () => OndeaFiltres.showSong(song.id),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}
