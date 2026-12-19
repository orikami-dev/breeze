/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: an artist on a TV. The header (round photo, name, its
/// listeners; Lire, Aléatoire, Suivre, Tous les titres, the remote on
/// Lire), its popular songs as rows, then shelves of large cards: Albums,
/// Singles et EP, related artists. The same profile and catalogue as the
/// phone's ArtistPage ([getArtistProfile], [getArtistCatalogFromProfile]);
/// offline, the artist is its downloaded songs.
library;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_collections.dart';
import 'package:musify/ongaku/tv/tv_lists.dart';
import 'package:musify/ongaku/tv/tv_player.dart' show BreezeTvTransport;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/artist_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/app_utils.dart' show asMapList;

/// How the TV artist page reads an artist (tests replace it).
typedef BreezeTvArtistLoader = Future<Map<String, dynamic>?> Function(
  String id,
  Map? data,
);

/// The phone's loader, with the same arguments as ArtistPage.
Future<Map<String, dynamic>?> _phoneArtist(String id, Map? data) =>
    getArtistProfile(
      id,
      preferredName: data?['title']?.toString(),
      preferredImage: data?['image']?.toString(),
      sourceSongId: data?['sourceSongId']?.toString(),
      sourceVideoAuthor: data?['videoAuthor']?.toString(),
      preferredVerified: data?['isVerifiedArtist'] == true,
    );

BreezeTvArtistLoader breezeTvArtistLoader = _phoneArtist;

/// The songs of an artist (all its releases), as the phone's « Tous les
/// titres » and its play buttons read them.
Future<List<Map>> Function(Map artist) breezeTvArtistCatalog = (artist) async {
  final catalog = await getArtistCatalogFromProfile(artist);
  return [
    for (final song in (catalog?['list'] as List?) ?? const [])
      if (song is Map) song,
  ];
};

class BreezeTvArtistPage extends StatefulWidget {
  const BreezeTvArtistPage({
    super.key,
    required this.artistId,
    this.artistData,
  });

  final String artistId;
  final Map? artistData;

  @override
  State<BreezeTvArtistPage> createState() => _BreezeTvArtistPageState();
}

class _BreezeTvArtistPageState extends State<BreezeTvArtistPage> {
  Map<String, dynamic>? _artist;
  bool _loading = true;
  Future<List<Map>>? _catalog;

  @override
  void initState() {
    super.initState();
    if (!offlineMode.value) _load();
  }

  Future<void> _load() async {
    try {
      _artist = await breezeTvArtistLoader(widget.artistId, widget.artistData);
    } catch (e) {
      logger.log('Breeze TV: an artist did not load', error: e);
    }
    if (mounted) setState(() => _loading = false);
  }

  /// The catalogue, read once (Lire, Aléatoire, Télécharger share it).
  Future<List<Map>> _songs() {
    final artist = _artist;
    if (artist == null) return Future.value(const []);
    return _catalog ??= breezeTvArtistCatalog(artist).catchError((Object e) {
      logger.log('Breeze TV: an artist catalogue did not load', error: e);
      _catalog = null;
      return const <Map>[];
    });
  }

  String get _id => _artist?['ytid']?.toString() ?? widget.artistId;

  String get _name =>
      _artist?['title']?.toString() ??
      widget.artistData?['title']?.toString() ??
      '';

  @override
  Widget build(BuildContext context) {
    if (offlineMode.value) {
      // Offline, the artist is its downloaded songs (as on the phone).
      return BreezeTvPlaylistPage(
        playlistId: widget.artistId,
        playlistData: artistPlaylistData({
          'ytid': widget.artistId,
          'title': _name,
          'image': widget.artistData?['image'],
        }),
        kind: BreezeTvListKind.artist,
      );
    }
    final l10n = context.l10n!;
    final tv = TvStrings.of(context);
    final artist = _artist;
    final image =
        artist?['image']?.toString() ?? widget.artistData?['image']?.toString();
    final top = [
      for (final entry in asMapList(artist?['topSongs']))
        if (entry['song'] is Map)
          Map<String, dynamic>.from(entry['song'] as Map),
    ];
    final releases = asMapList(artist?['releases']);
    final albums = releases.where((r) => !isSingleOrEpRelease(r)).toList();
    final singles = releases.where(isSingleOrEpRelease).toList();
    final related = asMapList(artist?['relatedArtists']);
    final listeners = artist?['monthlyListeners']?.toString();
    final ready = artist != null;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: BreezeTvPage(
        band: 150,
        keepStart: true,
        children: [
          BreezeTvHero(
            key: const ValueKey('breeze-tv-list-header'),
            size: 150,
            round: true,
            artwork: image == null || image.isEmpty
                ? breezeTvIconArt(context, Icons.person_rounded)
                : OngakuCoverImage(image),
            eyebrow: tv.artist,
            title: _name.isEmpty ? tv.artist : _name,
            subtitle: listeners,
            buttons: [
              BreezeTvButton(
                key: const ValueKey('breeze-tv-list-play'),
                autofocus: true,
                icon: Icons.play_arrow_rounded,
                label: tv.play,
                onTap: () async =>
                    BreezeTvTransport.instance.playAll(await _songs()),
              ),
              BreezeTvButton(
                key: const ValueKey('breeze-tv-list-shuffle'),
                icon: Icons.shuffle_rounded,
                label: tv.shuffle,
                onTap: () async => BreezeTvTransport.instance.playAll(
                  await _songs(),
                  shuffle: true,
                ),
              ),
              if (ready)
                BreezeTvLikeButton(
                  id: _id,
                  follow: true,
                  data: () => artistPlaylistData(artist, songs: const []),
                ),
              if (ready)
                BreezeTvButton(
                  key: const ValueKey('breeze-tv-list-all'),
                  icon: Icons.queue_music_rounded,
                  label: l10n.allSongs,
                  onTap: () => context.push(
                    NavigationManager.artistSongsPath(context, _id),
                    extra: artistPlaylistData(artist),
                  ),
                ),
            ],
          ),
          if (_loading)
            BreezeTvMessage(tv.loading, busy: true)
          else if (!ready)
            BreezeTvMessage(l10n.artistNotFound),
          if (top.isNotEmpty) _RowTitle(tv.popular),
          for (var i = 0; i < top.length; i++)
            BreezeTvSongRow(
              key: ValueKey('breeze-tv-song-$i'),
              songs: top,
              index: i,
              number: i + 1,
              listTitle: _name,
            ),
          _releases(
            context,
            const ValueKey('breeze-tv-artist-albums'),
            l10n.albums,
            albums,
          ),
          _releases(
            context,
            const ValueKey('breeze-tv-artist-singles'),
            l10n.singlesAndEps,
            singles,
          ),
          _artists(context, related),
          if (ready) BreezeTvHint(tv.remoteHint),
        ],
      ),
    );
  }

  Widget _releases(
    BuildContext context,
    Key key,
    String title,
    List<Map<String, dynamic>> items,
  ) {
    final l10n = context.l10n!;
    return BreezeTvRow.shelf(
      key: key,
      title: title,
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final release = items[index];
        final name = release['title']?.toString() ?? '';
        final type = switch (release['releaseType']?.toString()) {
          'single' => l10n.single,
          'ep' => 'EP',
          _ => l10n.album,
        };
        final subtitle = breezeTvFacts([type, release['year']]);
        void open() {
          final id = release['ytid']?.toString() ?? '';
          if (id.isEmpty) return;
          context.push(
            NavigationManager.albumPath(context, id),
            extra: release,
          );
        }

        return BreezeTvCard(
          artwork: OngakuCoverImage(release['image']?.toString()),
          title: name,
          subtitle: subtitle,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: name,
            subtitle: subtitle,
            artwork: OngakuCoverImage(release['image']?.toString()),
            actions: breezeTvCollectionActions(context, open: open),
          ),
        );
      },
    );
  }

  Widget _artists(BuildContext context, List<Map<String, dynamic>> items) {
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-artist-related'),
      title: context.l10n!.suggestedArtists,
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final other = items[index];
        return BreezeTvCard(
          round: true,
          artwork: OngakuCoverImage(other['image']?.toString()),
          title: other['title']?.toString() ?? '',
          onTap: () {
            final id = other['ytid']?.toString() ?? '';
            if (id.isEmpty) return;
            context.push(
              NavigationManager.artistPath(context, id),
              extra: other,
            );
          },
        );
      },
    );
  }
}

/// The title above rows that are not a shelf (the popular songs).
class _RowTitle extends StatelessWidget {
  const _RowTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        10,
        TvMetrics.pageEnd,
        8,
      ),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: TvMetrics.rowTitle,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}
