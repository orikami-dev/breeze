/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1: the pages of songs on a TV (a playlist, an album, an
/// artist's songs, the favourites, the downloads, the history, a mix, every
/// song of the library, the files of the device). They read the same data
/// as the phone pages (the same loader, the same lists) and show it as a
/// [BreezeTvSongsView].
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart'
    show librarySongs;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/ongaku/tv/tv_lists.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// What kind of list a [BreezeTvPlaylistPage] shows (its eyebrow).
enum BreezeTvListKind { playlist, album, artist }

/// A playlist, an album or an artist's songs (the phone's PlaylistPage):
/// read with the phone's loader, [getPlaylistInfoForWidget], with the same
/// arguments.
class BreezeTvPlaylistPage extends StatefulWidget {
  const BreezeTvPlaylistPage({
    super.key,
    this.playlistId,
    this.playlistData,
    this.kind = BreezeTvListKind.playlist,
  });

  final String? playlistId;
  final Map? playlistData;
  final BreezeTvListKind kind;

  @override
  State<BreezeTvPlaylistPage> createState() => _BreezeTvPlaylistPageState();
}

class _BreezeTvPlaylistPageState extends State<BreezeTvPlaylistPage> {
  Map? _playlist;
  bool _loading = true;
  bool _failed = false;
  late Future<Map?> _future;

  bool get _isArtist => widget.kind == BreezeTvListKind.artist;

  @override
  void initState() {
    super.initState();
    _playlist = widget.playlistData;
    _future = _load();
  }

  /// As the phone page: the data it was opened with, when it has its
  /// songs, else the loader.
  Future<Map?> _load() async {
    final initial = widget.playlistData;
    final id = initial?['ytid']?.toString() ?? widget.playlistId;
    try {
      final list = initial?['list'] as List?;
      final fetch =
          initial == null || list == null || (!_isArtist && list.isEmpty);
      if (fetch && id != null) {
        final loaded = await getPlaylistInfoForWidget(
          id,
          isArtist: _isArtist,
          artistName: initial?['title']?.toString(),
          artistImage: initial?['image']?.toString(),
          sourceSongId: initial?['sourceSongId']?.toString(),
          sourceVideoAuthor: initial?['videoAuthor']?.toString(),
          preferredVerified: initial?['isVerifiedArtist'] == true,
        );
        if (loaded != null) _playlist = loaded;
        _failed = loaded == null && initial == null;
      }
    } catch (e) {
      logger.log('Breeze TV: a playlist did not load', error: e);
      _failed = true;
    }
    if (mounted) setState(() => _loading = false);
    return _playlist;
  }

  void _retry() {
    setState(() {
      _loading = true;
      _failed = false;
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final playlist = _playlist;
    final songs = [
      for (final song in (playlist?['list'] as List?) ?? const [])
        if (song is Map) song,
    ];
    final title =
        playlist?['title']?.toString() ?? (_isArtist ? tv.artist : tv.playlist);
    final id =
        playlist?['ytid']?.toString() ??
        widget.playlistData?['ytid']?.toString() ??
        widget.playlistId ??
        '';
    final userMade = playlist?['source'] == 'user-created';
    final canLike =
        !_isArtist && !userMade && id.isNotEmpty && !offlineMode.value;
    final image = playlist?['image']?.toString();
    final year = playlist?['year']?.toString();
    final author = playlist?['artist']?.toString();
    return BreezeTvSongsView(
      eyebrow: switch (widget.kind) {
        BreezeTvListKind.playlist => tv.playlist,
        BreezeTvListKind.album => tv.album,
        BreezeTvListKind.artist => tv.artist,
      },
      title: title,
      round: _isArtist,
      artwork: image == null || image.isEmpty
          ? breezeTvIconArt(
              context,
              _isArtist ? Icons.person_rounded : Icons.queue_music_rounded,
            )
          : OngakuCoverImage(image),
      subtitle: _loading
          ? breezeTvFacts([author, year])
          : breezeTvFacts([
              if (!_isArtist) author,
              year,
              breezeTvSongFacts(context, songs),
            ]),
      songs: songs,
      loading: _loading,
      failed: _failed,
      onRetry: _retry,
      resolve: _loading
          ? () async {
              final loaded = await _future;
              return [
                for (final song in (loaded?['list'] as List?) ?? const [])
                  if (song is Map) song,
              ];
            }
          : null,
      like: canLike ? BreezeTvLikeButton(id: id, data: () => _playlist) : null,
    );
  }
}

/// Favoris, Téléchargés, Lectures récentes (the phone's UserSongsPage):
/// the same lists, as they change.
class BreezeTvUserSongsPage extends StatelessWidget {
  const BreezeTvUserSongsPage({super.key, required this.page});

  /// `liked`, `offline` or `recents`.
  final String page;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n!;
    final tv = TvStrings.of(context);
    final String title;
    final IconData icon;
    final ValueListenable<List> source;
    switch (page) {
      case 'liked':
        (title, icon, source) = (
          l10n.likedSongs,
          Icons.star_rounded,
          userLikedSongsList,
        );
      case 'offline':
        (title, icon, source) = (
          l10n.offlineSongs,
          Icons.download_done_rounded,
          ondeaOfflineSongsView,
        );
      default:
        (title, icon, source) = (
          l10n.recentlyPlayed,
          Icons.history_rounded,
          userRecentlyPlayed,
        );
    }
    return ValueListenableBuilder<List>(
      valueListenable: source,
      builder: (context, list, _) => BreezeTvSongsView(
        eyebrow: tv.playlist,
        title: title,
        artwork: breezeTvIconArt(context, icon),
        songs: list.whereType<Map>().toList(),
        download: page != 'offline',
      ),
    );
  }
}

/// A list of songs made by the app (the phone's OndeaSongListPage: a mix,
/// the Mix du jour, a smart playlist, a song's mix, a free catalogue).
class BreezeTvMixPage extends StatelessWidget {
  const BreezeTvMixPage({
    super.key,
    required this.title,
    required this.songs,
    required this.colors,
    this.subtitle,
    this.cover,
  });

  final String title;
  final String? subtitle;
  final List<Map> songs;
  final List<Color> colors;
  final Widget? cover;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return BreezeTvSongsView(
      eyebrow: TvStrings.of(context).mix,
      title: title,
      artwork:
          cover ??
          BreezeTvTileArt(colors: colors, icon: Icons.auto_awesome_rounded),
      subtitle: subtitle == null || subtitle.isEmpty
          ? null
          : breezeTvFacts([subtitle, breezeTvSongFacts(context, songs)]),
      songs: songs,
    );
  }
}

/// Bibliothèque > Titres: every song of the library, A to Z (the phone's
/// [librarySongs]).
class BreezeTvAllSongsPage extends StatelessWidget {
  const BreezeTvAllSongsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        userLikedSongsList,
        userOfflineSongs,
        userCustomPlaylists,
        localSongs,
      ]),
      builder: (context, _) => BreezeTvSongsView(
        eyebrow: TvStrings.of(context).playlist,
        title: strings.libSongs,
        artwork: breezeTvIconArt(context, Icons.music_note_rounded),
        songs: librarySongs(
          liked: userLikedSongsList.value,
          offline: userOfflineSongs.value,
          playlists: userCustomPlaylists.value,
          local: localSongs.value,
        ),
        download: false,
      ),
    );
  }
}

/// Bibliothèque > Fichiers de l'appareil: the songs found on the device.
class BreezeTvLocalFilesPage extends StatelessWidget {
  const BreezeTvLocalFilesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Map>>(
      valueListenable: localSongs,
      builder: (context, songs, _) => BreezeTvSongsView(
        eyebrow: TvStrings.of(context).playlist,
        title: OngakuStrings.of(context).localFiles,
        artwork: breezeTvIconArt(context, Icons.folder_open_rounded),
        songs: songs,
        download: false,
      ),
    );
  }
}
