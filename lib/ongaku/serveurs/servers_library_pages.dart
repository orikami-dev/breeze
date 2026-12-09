/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Library > Serveurs: the music of the servers, with Breeze's own parts
/// (large titles, square tiles, Musify's song rows, Play / Shuffle).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show OndeaEmptyMessage;
import 'package:musify/ongaku/l10n/serveurs_strings.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show OndeaPill;
import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/serveurs/servers_settings_page.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/app_utils.dart' show getItemBorderRadius;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/playlist_page/playlist_action_buttons.dart';
import 'package:musify/widgets/song_bar.dart';

/// Plays [songs] from [index], or shuffled.
Future<void> playServerSongs(
  List<Map> songs, {
  int index = 0,
  bool shuffle = false,
}) async {
  if (songs.isEmpty) return;
  await audioHandler.addPlaylistToQueue(
    List<Map>.from(songs),
    replace: true,
    startIndex: shuffle ? null : index,
    shuffle: shuffle,
  );
}

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));

/// Library > Serveurs.
class ServersLibraryPage extends StatefulWidget {
  const ServersLibraryPage({super.key, this.store});

  final ServerStore? store;

  @override
  State<ServersLibraryPage> createState() => _ServersLibraryPageState();
}

class _ServersLibraryPageState extends State<ServersLibraryPage> {
  late final ServerStore _store = widget.store ?? ServerStore.instance;
  String? _selectedId;
  Future<List<ServerAlbum>>? _recent;

  @override
  void initState() {
    super.initState();
    _store.load();
    offlineMode.addListener(_refresh);
    _select(_store.servers.value.firstOrNull);
  }

  @override
  void dispose() {
    offlineMode.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _select(_server));
  }

  MusicServer? get _server {
    final servers = _store.servers.value;
    return servers.where((s) => s.id == _selectedId).firstOrNull ??
        servers.firstOrNull;
  }

  void _select(MusicServer? server) {
    _selectedId = server?.id;
    _recent = null;
    if (server == null || offlineMode.value) return;
    unawaited(
      _store.check(server).then((status) {
        if (!mounted || _selectedId != server.id) return;
        if (status == ServerStatus.online) {
          setState(() {
            _recent = _store
                .catalogFor(server)
                ?.albums(limit: 12, sort: ServerAlbumSort.newest);
          });
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([_store.servers, _store.statuses]),
        builder: (context, _) => CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: s.servers, showBack: true),
            ),
            ..._body(context, s),
            const SliverMiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(BuildContext context, ServeursStrings s) {
    final servers = _store.servers.value;
    if (offlineMode.value) {
      return [
        SliverToBoxAdapter(
          child: OndeaEmptyMessage(
            icon: FluentIcons.cloud_off_24_regular,
            title: s.offlineTitle,
            body: s.offlineBody,
          ),
        ),
      ];
    }
    final server = _server;
    if (server == null) {
      return [
        SliverToBoxAdapter(
          child: OndeaEmptyMessage(
            icon: FluentIcons.server_24_regular,
            title: s.emptyTitle,
            body: s.emptyBody,
            action: s.addServer,
            onAction: () => _push(context, ServerEditPage(store: _store)),
          ),
        ),
      ];
    }
    final margin = ongakuPageMargin(context);
    final status = _store.statusOf(server.id);
    final catalog = _store.catalogFor(server);
    return [
      if (servers.length > 1)
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(margin, 14, margin, 0),
            child: Row(
              children: [
                for (final item in servers)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: OndeaPill(
                      label: item.displayName,
                      selected: item.id == server.id,
                      onTap: () => setState(() => _select(item)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      if (status == ServerStatus.unreachable ||
          status == ServerStatus.needsLogin ||
          catalog == null)
        SliverToBoxAdapter(
          child: OndeaEmptyMessage(
            icon: status == ServerStatus.needsLogin || catalog == null
                ? FluentIcons.lock_closed_24_regular
                : FluentIcons.plug_disconnected_24_regular,
            title: s.status(catalog == null ? ServerStatus.needsLogin : status),
            body: status == ServerStatus.needsLogin || catalog == null
                ? s.needsLoginBody
                : s.unreachableBody,
            action: status == ServerStatus.needsLogin || catalog == null
                ? s.settings
                : s.retry,
            onAction: status == ServerStatus.needsLogin || catalog == null
                ? () => _push(
                    context,
                    ServerEditPage(server: server, store: _store),
                  )
                : () => setState(() => _select(server)),
          ),
        )
      else ...[
        SliverPadding(
          padding: EdgeInsets.only(left: margin, top: 8),
          sliver: SliverList.list(
            children: [
              _CategoryRow(
                icon: Icons.mic_none_rounded,
                label: s.artists,
                onTap: () =>
                    _push(context, ServerArtistsPage(catalog: catalog)),
              ),
              _CategoryRow(
                icon: Icons.album_outlined,
                label: s.albums,
                onTap: () => _push(
                  context,
                  ServerAlbumsPage(
                    title: s.albums,
                    catalog: catalog,
                    loader: (offset, limit) =>
                        catalog.albums(offset: offset, limit: limit),
                  ),
                ),
              ),
              _CategoryRow(
                icon: Icons.queue_music_rounded,
                label: s.playlists,
                onTap: () =>
                    _push(context, ServerPlaylistsPage(catalog: catalog)),
              ),
              _CategoryRow(
                icon: FluentIcons.tag_24_regular,
                label: s.genres,
                last: true,
                onTap: () => _push(context, ServerGenresPage(catalog: catalog)),
              ),
            ],
          ),
        ),
        if (_recent != null)
          FutureBuilder<List<ServerAlbum>>(
            future: _recent,
            builder: (context, snapshot) {
              final albums = snapshot.data ?? const <ServerAlbum>[];
              if (albums.isEmpty) return const SliverToBoxAdapter();
              return SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: OngakuSectionTitle(title: s.recentlyAdded),
                  ),
                  _AlbumGrid(albums: albums, catalog: catalog),
                ],
              );
            },
          ),
      ],
    ];
  }
}

/// A row of the hub, like the Library's categories.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final faint = colorScheme.onSurface.withValues(alpha: 0.18);
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 54,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 40,
              child: Icon(icon, size: 26, color: colorScheme.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: last
                      ? null
                      : Border(bottom: BorderSide(color: faint, width: 0.5)),
                ),
                child: Padding(
                  padding: EdgeInsets.only(right: margin),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 24,
                        color: colorScheme.onSurface.withValues(alpha: 0.3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Loads a list page by page while it scrolls.
class _Paged<T> {
  _Paged(this.loader, {this.pageSize = 100});

  final Future<List<T>> Function(int offset, int limit) loader;
  final int pageSize;
  final items = <T>[];
  bool loading = false;
  bool done = false;
  bool failed = false;

  Future<void> more(VoidCallback changed) async {
    if (loading || done) return;
    loading = true;
    failed = false;
    changed();
    try {
      final page = await loader(items.length, pageSize);
      items.addAll(page);
      if (page.length < pageSize) done = true;
    } catch (_) {
      failed = true;
    } finally {
      loading = false;
      changed();
    }
  }
}

/// A page whose list loads page by page: title, then [itemsSliver].
abstract class _PagedPageState<W extends StatefulWidget, T> extends State<W> {
  late final _Paged<T> paged = _Paged(loader);

  Future<List<T>> loader(int offset, int limit);
  String get title;
  Widget itemsSliver(BuildContext context, List<T> items);

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    unawaited(paged.more(_changed));
  }

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 600) unawaited(paged.more(_changed));
          return false;
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(title: title, showBack: true),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            if (paged.items.isNotEmpty) itemsSliver(context, paged.items),
            SliverToBoxAdapter(
              child: paged.loading
                  ? const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : paged.failed
                  ? OndeaEmptyMessage(
                      icon: FluentIcons.plug_disconnected_24_regular,
                      title: s.loadFailed,
                      action: s.retry,
                      onAction: () => unawaited(paged.more(_changed)),
                    )
                  : paged.items.isEmpty
                  ? OndeaEmptyMessage(
                      icon: FluentIcons.music_note_2_24_regular,
                      title: s.nothing,
                    )
                  : const SizedBox(height: 12),
            ),
            const SliverMiniPlayerBottomSpace(),
          ],
        ),
      ),
    );
  }
}

/// A row with a round or square picture and a chevron.
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.title,
    required this.onTap,
    this.subtitle,
    this.image,
    this.round = false,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final String? image;
  final bool round;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final picture = SizedBox.square(
      dimension: 52,
      child: icon != null
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: colorScheme.primary),
            )
          : round
          ? ClipOval(child: OngakuCoverImage(image))
          : ClipRSuperellipse(
              borderRadius: BorderRadius.circular(8),
              child: OngakuCoverImage(image),
            ),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: margin, vertical: 6),
        child: Row(
          children: [
            picture,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: colorScheme.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                ],
              ),
            ),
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

/// Albums in a grid of square tiles.
class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.albums, required this.catalog});

  final List<ServerAlbum> albums;
  final ServerCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    final scaler = MediaQuery.textScalerOf(context);
    const width = 170.0;
    final text = scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4 + 10;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(margin, 4, margin, 8),
      sliver: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200,
          mainAxisSpacing: 16,
          crossAxisSpacing: 14,
          childAspectRatio: width / (width + text),
        ),
        itemCount: albums.length,
        itemBuilder: (context, i) {
          final album = albums[i];
          return OngakuSquareTile(
            artwork: OngakuCoverImage(album.image),
            title: album.title,
            subtitle: album.artist,
            onTap: () => openServerAlbum(context, catalog, album),
          );
        },
      ),
    );
  }
}

/// Opens [album]'s page.
Future<void> openServerAlbum(
  BuildContext context,
  ServerCatalog catalog,
  ServerAlbum album,
) => _push(
  context,
  ServerSongsPage(
    title: album.title,
    subtitle: [
      if (album.artist.isNotEmpty) album.artist,
      if (album.year != null && album.year! > 0) '${album.year}',
    ].join(' · '),
    image: album.image,
    loader: () => catalog.albumSongs(album.id),
    onSubtitleTap: album.artistId == null
        ? null
        : (context) => _push(
            context,
            ServerArtistPage(
              catalog: catalog,
              artist: ServerArtist(
                serverId: album.serverId,
                id: album.artistId!,
                name: album.artist,
              ),
            ),
          ),
  ),
);

class ServerArtistsPage extends StatefulWidget {
  const ServerArtistsPage({super.key, required this.catalog});

  final ServerCatalog catalog;

  @override
  State<ServerArtistsPage> createState() => _ServerArtistsPageState();
}

class _ServerArtistsPageState
    extends _PagedPageState<ServerArtistsPage, ServerArtist> {
  @override
  String get title => ServeursStrings.of(context).artists;

  @override
  Future<List<ServerArtist>> loader(int offset, int limit) =>
      widget.catalog.artists(offset: offset, limit: limit);

  @override
  Widget itemsSliver(BuildContext context, List<ServerArtist> items) =>
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, i) => _ItemRow(
          title: items[i].name,
          image: items[i].image,
          round: true,
          onTap: () => _push(
            context,
            ServerArtistPage(catalog: widget.catalog, artist: items[i]),
          ),
        ),
      );
}

class ServerAlbumsPage extends StatefulWidget {
  const ServerAlbumsPage({
    super.key,
    required this.title,
    required this.catalog,
    required this.loader,
  });

  final String title;
  final ServerCatalog catalog;
  final Future<List<ServerAlbum>> Function(int offset, int limit) loader;

  @override
  State<ServerAlbumsPage> createState() => _ServerAlbumsPageState();
}

class _ServerAlbumsPageState
    extends _PagedPageState<ServerAlbumsPage, ServerAlbum> {
  @override
  String get title => widget.title;

  @override
  Future<List<ServerAlbum>> loader(int offset, int limit) =>
      widget.loader(offset, limit);

  @override
  Widget itemsSliver(BuildContext context, List<ServerAlbum> items) =>
      _AlbumGrid(albums: items, catalog: widget.catalog);
}

class ServerPlaylistsPage extends StatefulWidget {
  const ServerPlaylistsPage({super.key, required this.catalog});

  final ServerCatalog catalog;

  @override
  State<ServerPlaylistsPage> createState() => _ServerPlaylistsPageState();
}

class _ServerPlaylistsPageState
    extends _PagedPageState<ServerPlaylistsPage, ServerPlaylist> {
  @override
  String get title => ServeursStrings.of(context).playlists;

  @override
  Future<List<ServerPlaylist>> loader(int offset, int limit) async =>
      offset > 0 ? const [] : widget.catalog.playlists();

  @override
  Widget itemsSliver(BuildContext context, List<ServerPlaylist> items) {
    final s = ServeursStrings.of(context);
    return SliverList.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        final playlist = items[i];
        return _ItemRow(
          title: playlist.name,
          subtitle: playlist.songCount == null
              ? null
              : s.songCount(playlist.songCount!),
          image: playlist.image,
          icon: playlist.image == null ? Icons.queue_music_rounded : null,
          onTap: () => _push(
            context,
            ServerSongsPage(
              title: playlist.name,
              image: playlist.image,
              loader: () => widget.catalog.playlistSongs(playlist.id),
            ),
          ),
        );
      },
    );
  }
}

class ServerGenresPage extends StatefulWidget {
  const ServerGenresPage({super.key, required this.catalog});

  final ServerCatalog catalog;

  @override
  State<ServerGenresPage> createState() => _ServerGenresPageState();
}

class _ServerGenresPageState
    extends _PagedPageState<ServerGenresPage, ServerGenre> {
  @override
  String get title => ServeursStrings.of(context).genres;

  @override
  Future<List<ServerGenre>> loader(int offset, int limit) async =>
      offset > 0 ? const [] : widget.catalog.genres();

  @override
  Widget itemsSliver(BuildContext context, List<ServerGenre> items) =>
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, i) {
          final genre = items[i];
          return _ItemRow(
            title: genre.name,
            icon: FluentIcons.tag_24_regular,
            onTap: () => _push(
              context,
              ServerAlbumsPage(
                title: genre.name,
                catalog: widget.catalog,
                loader: (offset, limit) => widget.catalog.genreAlbums(
                  genre,
                  offset: offset,
                  limit: limit,
                ),
              ),
            ),
          );
        },
      );
}

/// An artist: Shuffle (songs of the first albums), then the albums.
class ServerArtistPage extends StatefulWidget {
  const ServerArtistPage({
    super.key,
    required this.catalog,
    required this.artist,
  });

  final ServerCatalog catalog;
  final ServerArtist artist;

  @override
  State<ServerArtistPage> createState() => _ServerArtistPageState();
}

class _ServerArtistPageState extends State<ServerArtistPage> {
  late Future<List<ServerAlbum>> _albums = widget.catalog.artistAlbums(
    widget.artist.id,
  );
  bool _shuffling = false;

  Future<void> _shuffle(List<ServerAlbum> albums) async {
    if (_shuffling) return;
    setState(() => _shuffling = true);
    try {
      final songs = <Map>[];
      for (final album in albums.take(12)) {
        songs.addAll(await widget.catalog.albumSongs(album.id));
        if (songs.length >= 300) break;
      }
      await playServerSongs(songs, shuffle: true);
    } catch (_) {
      if (mounted) showToast(context, ServeursStrings.of(context).loadFailed);
    } finally {
      if (mounted) setState(() => _shuffling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: FutureBuilder<List<ServerAlbum>>(
        future: _albums,
        builder: (context, snapshot) {
          final albums = snapshot.data ?? const <ServerAlbum>[];
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: widget.artist.name,
                  showBack: true,
                ),
              ),
              if (snapshot.connectionState != ConnectionState.done)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (snapshot.hasError)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: FluentIcons.plug_disconnected_24_regular,
                    title: s.loadFailed,
                    action: s.retry,
                    onAction: () => setState(() {
                      _albums = widget.catalog.artistAlbums(widget.artist.id);
                    }),
                  ),
                )
              else if (albums.isEmpty)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: FluentIcons.music_note_2_24_regular,
                    title: s.nothing,
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(margin, 16, margin, 8),
                    child: FilledButton.tonalIcon(
                      onPressed: _shuffling ? null : () => _shuffle(albums),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                      ),
                      icon: const Icon(FluentIcons.arrow_shuffle_24_regular),
                      label: Text(s.shuffle),
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: OngakuSectionTitle(title: s.albums)),
                _AlbumGrid(albums: albums, catalog: widget.catalog),
              ],
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}

/// An album or a playlist: cover, title, subtitle, Play / Shuffle, add to
/// the queue, then Musify's song rows (like, add to a playlist...).
class ServerSongsPage extends StatefulWidget {
  const ServerSongsPage({
    super.key,
    required this.title,
    required this.loader,
    this.subtitle = '',
    this.image,
    this.onSubtitleTap,
  });

  final String title;
  final String subtitle;
  final String? image;
  final Future<List<Map<String, dynamic>>> Function() loader;
  final void Function(BuildContext context)? onSubtitleTap;

  @override
  State<ServerSongsPage> createState() => _ServerSongsPageState();
}

class _ServerSongsPageState extends State<ServerSongsPage> {
  late Future<List<Map<String, dynamic>>> _songs = widget.loader();

  @override
  Widget build(BuildContext context) {
    final s = ServeursStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final width = MediaQuery.sizeOf(context).width;
    final cover = (width * 0.62).clamp(160.0, 300.0);
    return Scaffold(
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _songs,
        builder: (context, snapshot) {
          final songs = snapshot.data ?? const <Map<String, dynamic>>[];
          return CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: OngakuBackButton(),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
                  child: Column(
                    children: [
                      SizedBox.square(
                        dimension: cover,
                        child: ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(14),
                          child: OngakuCoverImage(widget.image),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      if (widget.subtitle.isNotEmpty)
                        TextButton(
                          onPressed: widget.onSubtitleTap == null
                              ? null
                              : () => widget.onSubtitleTap!(context),
                          child: Text(
                            widget.subtitle,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              color: widget.onSubtitleTap == null
                                  ? colorScheme.onSurface.withValues(alpha: 0.6)
                                  : colorScheme.primary,
                            ),
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
              if (snapshot.connectionState != ConnectionState.done)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (snapshot.hasError)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: FluentIcons.plug_disconnected_24_regular,
                    title: s.loadFailed,
                    action: s.retry,
                    onAction: () => setState(() => _songs = widget.loader()),
                  ),
                )
              else if (songs.isEmpty)
                SliverToBoxAdapter(
                  child: OndeaEmptyMessage(
                    icon: FluentIcons.music_note_2_24_regular,
                    title: s.nothing,
                  ),
                )
              else ...[
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      PlaylistActionButtons(
                        onPlay: () => playServerSongs(songs),
                        onShuffle: () => playServerSongs(songs, shuffle: true),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          OngakuCircleButton(
                            icon: FluentIcons.text_bullet_list_add_24_regular,
                            tooltip: s.addToQueue,
                            onTap: () async {
                              for (final song in songs) {
                                await audioHandler.addToQueue(song);
                              }
                              if (context.mounted) {
                                showToast(context, s.addedToQueue);
                              }
                            },
                          ),
                          const SizedBox(width: 12),
                          Text(
                            s.songCount(songs.length),
                            style: TextStyle(
                              fontSize: 14,
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.55,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  sliver: SliverList.builder(
                    itemCount: songs.length,
                    itemBuilder: (context, i) => SongBar(
                      songs[i],
                      true,
                      key: ValueKey(songs[i]['ytid']),
                      showMusicDuration: true,
                      borderRadius: getItemBorderRadius(i, songs.length),
                      onPlay: () => playServerSongs(songs, index: i),
                    ),
                  ),
                ),
              ],
              const SliverMiniPlayerBottomSpace(),
            ],
          );
        },
      ),
    );
  }
}
