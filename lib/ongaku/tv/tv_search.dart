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
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/credits/search_request.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart' show ondeaGenres;
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart'
    show ondeaExplorePath;
import 'package:musify/ongaku/search/search_history.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_focus.dart' show breezeTvVoiceSearch;
import 'package:musify/ongaku/tv/tv_home.dart' show breezeTvSongShelf;
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/router_service.dart';

/// Where the TV search looks (tests give fake sources).
OndeaSearchSources? breezeTvSearchSources;

/// Breeze 3.0 (tv10): Recherche on a TV, voice first. A large « Parler »
/// button (Android's speech recognition, like the remote's search key)
/// and the field, which opens the TV's keyboard on OK only. Before a
/// search: the recent searches and genres to browse; after: shelves of
/// Titres, Artistes, Albums and Playlists.
class BreezeTvSearchPage extends StatefulWidget {
  const BreezeTvSearchPage({super.key});

  @override
  State<BreezeTvSearchPage> createState() => _BreezeTvSearchPageState();
}

class _BreezeTvSearchPageState extends State<BreezeTvSearchPage> {
  final _controller = TextEditingController();
  late final _text = FocusNode(
    debugLabel: 'Breeze TV search field',
    canRequestFocus: false,
    onKeyEvent: _onFieldKey,
  );
  bool _editing = false;

  String _query = '';
  bool _loading = false;
  bool _failed = false;
  int _generation = 0;
  List<Map> _songs = const [];
  List<Map> _artists = const [];
  List<Map> _albums = const [];
  List<Map> _playlists = const [];

  /// The field's place in the first row (its node, to come back to it).
  FocusNode? _fieldNode;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTextFocus);
    ondeaSearchRequest.addListener(_requested);
    WidgetsBinding.instance.addPostFrameCallback((_) => _requested());
  }

  @override
  void dispose() {
    ondeaSearchRequest.removeListener(_requested);
    _text.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Words from the voice search (the remote's key or « Parler »).
  void _requested() {
    final query = ondeaSearchRequest.value;
    if (query == null || !mounted) return;
    ondeaSearchRequest.value = null;
    _controller.text = query;
    unawaited(_search(query));
  }

  void _onTextFocus() {
    if (!_text.hasFocus && _editing) {
      setState(() => _editing = false);
      _text.canRequestFocus = false;
    }
  }

  KeyEventResult _onFieldKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      _stopEditing(search: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _edit() {
    setState(() => _editing = true);
    _text.canRequestFocus = true;
    _text.requestFocus();
  }

  void _stopEditing({bool search = false}) {
    if (search) unawaited(_search(_controller.text));
    _fieldNode?.requestFocus();
  }

  Future<void> _search(String raw) async {
    final query = raw.trim();
    final generation = ++_generation;
    if (query == _query && !_failed && query.isNotEmpty && !_loading) {
      return;
    }
    setState(() {
      _query = query;
      _failed = false;
      _loading = query.isNotEmpty;
      _songs = _artists = _albums = _playlists = const [];
    });
    if (query.isEmpty) return;
    rememberSearch(query);
    final sources = breezeTvSearchSources ?? OndeaSearchSources.live;
    var failures = 0;
    Future<List<Map>> safe(Future<List<Map>> Function(String) fetch) async {
      try {
        return await fetch(query).timeout(const Duration(seconds: 15));
      } catch (e) {
        failures++;
        logger.log('Breeze TV: search failed', error: e);
        return const [];
      }
    }

    final results = await Future.wait([
      safe(sources.songs),
      safe(sources.artists),
      safe(sources.albums),
      safe(sources.playlists),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _failed = failures == results.length;
      _songs = results[0];
      _artists = results[1];
      _albums = results[2];
      _playlists = results[3];
    });
  }

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final nav = NavigationStrings.of(context);
    final empty =
        !_loading &&
        !_failed &&
        _songs.isEmpty &&
        _artists.isEmpty &&
        _albums.isEmpty &&
        _playlists.isEmpty;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: BreezeTvPage(
        children: [
          BreezeTvTitle(nav.search),
          _searchRow(context, tv),
          if (_query.isEmpty) ..._browse(context, tv, nav),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_query.isNotEmpty && (_failed || empty))
            _message(context, _failed ? tv.searchFailed : tv.noResults),
          if (_songs.isNotEmpty)
            breezeTvSongShelf(
              context,
              key: const ValueKey('breeze-tv-search-songs'),
              title: tv.songs,
              songs: _songs,
            ),
          if (_artists.isNotEmpty) _artistsRow(context, tv),
          if (_albums.isNotEmpty)
            _collectionRow(
              context,
              const ValueKey('breeze-tv-search-albums'),
              tv.albums,
              _albums,
            ),
          if (_playlists.isNotEmpty)
            _collectionRow(
              context,
              const ValueKey('breeze-tv-search-playlists'),
              tv.playlists,
              _playlists,
            ),
        ],
      ),
    );
  }

  Widget _searchRow(BuildContext context, TvStrings tv) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        4,
        TvMetrics.pageEnd,
        12,
      ),
      child: BreezeTvRow.custom(
        itemCount: 2,
        child: Row(
          children: [
            BreezeTvRowItem(
              index: 0,
              child: BreezeTvButton(
                key: const ValueKey('breeze-tv-speak'),
                autofocus: true,
                icon: Icons.mic_rounded,
                label: tv.speak,
                onTap: () => breezeTvVoiceSearch(context),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: BreezeTvRowItem(
                index: 1,
                child: Builder(builder: (context) => _field(context, tv)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(BuildContext context, TvStrings tv) {
    final colorScheme = Theme.of(context).colorScheme;
    _fieldNode = BreezeTvRow.nodeOf(context);
    return BreezeTvPressable(
      key: const ValueKey('breeze-tv-search-field'),
      onTap: _edit,
      semanticLabel: tv.searchHint,
      builder: (context, focused) => Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: colorScheme.onSurface.withValues(alpha: focused ? 0.14 : 0.08),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(
            color: focused || _editing
                ? colorScheme.primary
                : colorScheme.onSurface.withValues(alpha: 0.12),
            width: focused || _editing ? 3 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              size: 24,
              color: colorScheme.onSurface.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                key: const ValueKey('breeze-tv-search-text'),
                controller: _controller,
                focusNode: _text,
                readOnly: !_editing,
                textInputAction: TextInputAction.search,
                onSubmitted: (value) {
                  unawaited(_search(value));
                  _stopEditing();
                },
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: tv.searchHint,
                  hintStyle: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    color: colorScheme.onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _browse(
    BuildContext context,
    TvStrings tv,
    NavigationStrings nav,
  ) {
    final history = searchHistoryNotifier.value
        .map((e) => e.toString())
        .where((e) => e.trim().isNotEmpty)
        .take(12)
        .toList();
    return [
      if (history.isNotEmpty)
        BreezeTvRow.shelf(
          key: const ValueKey('breeze-tv-search-history'),
          title: tv.recentSearches,
          itemCount: history.length,
          itemWidth: TvMetrics.wideCard,
          height: 64,
          itemBuilder: (context, index) => BreezeTvButton(
            icon: Icons.history_rounded,
            label: history[index],
            expand: true,
            onTap: () {
              _controller.text = history[index];
              unawaited(_search(history[index]));
            },
          ),
        ),
      BreezeTvRow.shelf(
        key: const ValueKey('breeze-tv-search-genres'),
        title: tv.browse,
        itemCount: ondeaGenres.length,
        itemWidth: TvMetrics.wideCard,
        height: BreezeTvCard.shelfHeight(
          context,
          width: TvMetrics.wideCard,
          aspectRatio: 2,
        ),
        itemBuilder: (context, index) {
          final genre = ondeaGenres[index];
          final label = nav.genre(genre.key);
          return BreezeTvCard(
            width: TvMetrics.wideCard,
            aspectRatio: 2,
            artwork: BreezeTvTileArt(
              colors: genre.colors,
              icon: Icons.music_note_rounded,
              label: label,
            ),
            title: label,
            onTap: () => context.push('$ondeaExplorePath/genre/${genre.key}'),
          );
        },
      ),
    ];
  }

  Widget _message(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        24,
        TvMetrics.pageEnd,
        24,
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 19,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
    );
  }

  Widget _artistsRow(BuildContext context, TvStrings tv) {
    return BreezeTvRow.shelf(
      key: const ValueKey('breeze-tv-search-artists'),
      title: tv.artists,
      itemCount: _artists.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final artist = _artists[index];
        final name = artist['title']?.toString() ?? '';
        return BreezeTvCard(
          round: true,
          artwork: OngakuCoverImage(artist['image']?.toString()),
          title: name,
          onTap: () => _openArtist(context, artist),
        );
      },
    );
  }

  Widget _collectionRow(
    BuildContext context,
    Key key,
    String title,
    List<Map> items,
  ) {
    return BreezeTvRow.shelf(
      key: key,
      title: title,
      itemCount: items.length,
      itemWidth: TvMetrics.card,
      height: BreezeTvCard.shelfHeight(context),
      itemBuilder: (context, index) {
        final item = items[index];
        final name = item['title']?.toString() ?? '';
        final artist = item['artist']?.toString();
        void open() => _openCollection(context, item);
        return BreezeTvCard(
          artwork: OngakuCoverImage(item['image']?.toString()),
          title: name,
          subtitle: artist,
          onTap: open,
          onMenu: () => showBreezeTvActions(
            context,
            title: name,
            subtitle: artist,
            artwork: OngakuCoverImage(item['image']?.toString()),
            actions: breezeTvCollectionActions(context, open: open),
          ),
        );
      },
    );
  }
}

void _openArtist(BuildContext context, Map artist) {
  final id = artist['ytid']?.toString() ?? artist['title']?.toString() ?? '';
  if (id.isEmpty) return;
  context.push(
    '${NavigationManager.searchPath}/artist/${Uri.encodeComponent(id)}',
    extra: Map<String, dynamic>.from(artist),
  );
}

void _openCollection(BuildContext context, Map item) {
  final id = item['ytid']?.toString() ?? '';
  if (id.isEmpty || id == 'null') return;
  context.push('/home/playlist/$id');
}
