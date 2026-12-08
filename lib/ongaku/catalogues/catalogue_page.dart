/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/catalogues/audius_client.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/navigation/ondea_play.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show OndeaPill;
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// A free catalogue's page (Explore > Musique libre > Audius or Jamendo):
/// Audius' trending tracks by genre; Jamendo's popular albums and tracks;
/// the catalogue's credit and link at the bottom.
class FreeCataloguePage extends StatefulWidget {
  const FreeCataloguePage({super.key, required this.catalogue});

  final FreeCatalogue catalogue;

  /// The page of the catalogue named [id] in a route, or null (unknown, or
  /// Jamendo without a client id).
  static FreeCatalogue? catalogueOf(String? id) {
    final catalogue = FreeCatalogue.byId(id);
    return FreeMusicSettings.offered.contains(catalogue) ? catalogue : null;
  }

  @override
  State<FreeCataloguePage> createState() => _FreeCataloguePageState();
}

class _FreeCataloguePageState extends State<FreeCataloguePage> {
  String? _genre;
  late Future<List<CatalogueTrack>> _tracks;
  Future<List<CatalogueCollection>>? _albums;

  FreeCatalogue get _catalogue => widget.catalogue;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final music = FreeMusic.instance;
    _tracks = music.topTracks(_catalogue, genre: _genre);
    if (_catalogue == FreeCatalogue.jamendo) {
      _albums = music.jamendo.popularAlbums().catchError(
        (Object _) => <CatalogueCollection>[],
      );
    }
  }

  void _pickGenre(String? genre) {
    if (genre == _genre) return;
    setState(() {
      _genre = genre;
      _tracks = FreeMusic.instance.topTracks(_catalogue, genre: genre);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: ValueListenableBuilder<bool>(
        valueListenable: offlineMode,
        builder: (context, offline, _) => CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: _catalogue.label, showBack: true),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, 10, margin, 0),
                child: Text(
                  catalogueAbout(strings, _catalogue),
                  style: TextStyle(
                    fontSize: 15,
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
            if (offline)
              SliverToBoxAdapter(child: CatalogueMessage(text: strings.offline))
            else ...[
              if (_albums != null) _albumShelf(context),
              SliverToBoxAdapter(
                child: OngakuSectionTitle(
                  title: _catalogue == FreeCatalogue.audius
                      ? strings.trending
                      : strings.popular,
                ),
              ),
              if (_catalogue == FreeCatalogue.audius)
                SliverToBoxAdapter(child: _genreChips(context)),
              _trackList(context),
            ],
            SliverToBoxAdapter(child: CatalogueCredit(catalogue: _catalogue)),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
            const OndeaBottomInset(),
          ],
        ),
      ),
    );
  }

  Widget _genreChips(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    final margin = ongakuPageMargin(context);
    return SingleChildScrollView(
      key: const ValueKey('ondea-audius-genres'),
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(margin, 0, margin, 12),
      child: Row(
        children: [
          for (final genre in <String?>[null, ...audiusGenres])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OndeaPill(
                label: genre == null ? strings.all : strings.genre(genre),
                selected: genre == _genre,
                onTap: () => _pickGenre(genre),
              ),
            ),
        ],
      ),
    );
  }

  Widget _albumShelf(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    return SliverToBoxAdapter(
      child: FutureBuilder<List<CatalogueCollection>>(
        future: _albums,
        builder: (context, snapshot) {
          final albums = snapshot.data;
          if (albums == null || albums.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OngakuSectionTitle(title: strings.popularAlbums),
              CatalogueCollectionShelf(items: albums),
            ],
          );
        },
      ),
    );
  }

  Widget _trackList(BuildContext context) {
    final strings = CatalogueStrings.of(context);
    return FutureBuilder<List<CatalogueTrack>>(
      future: _tracks,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SliverToBoxAdapter(child: CatalogueLoading());
        }
        if (snapshot.hasError) {
          return SliverToBoxAdapter(
            child: CatalogueMessage(
              text: strings.unreachable(_catalogue.label),
              onRetry: () => setState(_load),
            ),
          );
        }
        final tracks = snapshot.data ?? const [];
        if (tracks.isEmpty) {
          return SliverToBoxAdapter(
            child: CatalogueMessage(text: strings.nothing),
          );
        }
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: _playButtons(context, tracks)),
            CatalogueSongsSliver(tracks: tracks),
          ],
        );
      },
    );
  }

  Widget _playButtons(BuildContext context, List<CatalogueTrack> tracks) {
    final strings = CatalogueStrings.of(context);
    final margin = ongakuPageMargin(context);
    final songs = [for (final t in tracks) t.toSong()];
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 0, margin, 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OndeaPill(
            label: strings.play,
            icon: Icons.play_arrow_rounded,
            selected: true,
            onTap: () => ondeaPlaySongs(context, songs),
          ),
          OndeaPill(
            label: strings.shuffle,
            icon: Icons.shuffle_rounded,
            selected: false,
            onTap: () => ondeaPlaySongs(context, songs, shuffle: true),
          ),
        ],
      ),
    );
  }
}
