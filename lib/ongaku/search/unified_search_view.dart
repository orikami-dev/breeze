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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/bibliotheque/library_widgets.dart'
    show OndeaEmptyMessage;
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_search.dart';
import 'package:musify/ongaku/credits/search_request.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart'
    show breezeTileTitleStyle;
import 'package:musify/ongaku/explore/tile_art.dart';
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/lyrics/lyrics_search.dart';
import 'package:musify/ongaku/lyrics/lyrics_search_view.dart';
import 'package:musify/ongaku/podcasts/podcast_widgets.dart'
    show PodcastSearchSliver;
import 'package:musify/ongaku/radio/radio_genres.dart';
import 'package:musify/ongaku/radio/radio_page.dart' show StationRowsSliver;
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart';
import 'package:musify/ongaku/search/search_field.dart';
import 'package:musify/ongaku/search/search_history.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/transfert/transfer_link_card.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/search_history_header.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/router_service.dart' show NavigationManager;
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/app_utils.dart' show getItemBorderRadius;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/widgets/artist_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';
import 'package:musify/widgets/song_bar.dart';

/// The Search tab: one field searching songs, artists, albums and
/// playlists (YouTube Music), radios (Radio Browser) and the files imported
/// from the phone at once, with filter chips; recent searches and a
/// "Browse" grid while the field is empty; voice search on Android. A
/// playlist link of another music app is offered for import instead of
/// being searched (Breeze 3.2).
class OndeaUnifiedSearch extends StatefulWidget {
  const OndeaUnifiedSearch({
    super.key,
    required this.sources,
    this.lyricsSearch,
  });

  final OndeaSearchSources sources;

  /// Breeze 2.4: the search by lyrics (tests give their own).
  final LyricsSearch? lyricsSearch;

  @override
  State<OndeaUnifiedSearch> createState() => _OndeaUnifiedSearchState();
}

class _OndeaUnifiedSearchState extends State<OndeaUnifiedSearch> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _loading = ValueNotifier(false);
  final _scroll = ScrollController();
  final _titleKey = GlobalKey();
  Timer? _debounce;
  int _request = 0;
  int _suggestionRequest = 0;
  List<String> _suggestions = const [];
  bool _voice = false;

  /// The query whose results show (empty: history and Browse).
  String _query = '';

  /// Breeze 3.2: the playlist whose link is in the field.
  PlaylistLink? _link;
  SearchFilter _filter = SearchFilter.all;

  List<Map> _songs = const [];
  List<Map> _artists = const [];
  List<Map> _albums = const [];
  List<Map> _playlists = const [];
  List<WorldStation> _radios = const [];
  List<Map> _phone = const [];
  CatalogueSearchResult _free = CatalogueSearchResult.empty; // Breeze 2.1
  List<Map> _servers = const []; // Breeze 2.1
  final _pending = <SearchKind>{};

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
    offlineMode.addListener(_refresh);
    // Breeze 2.4: a name tapped in « Crédits » is searched here.
    ondeaSearchRequest.addListener(_searchRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchRequested());
    unawaited(
      OndeaVoiceSearch.isAvailable().then((available) {
        if (mounted && available) setState(() => _voice = true);
      }),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _searchRequested() {
    final query = ondeaSearchRequest.value;
    if (query == null || !mounted) return;
    ondeaSearchRequest.value = null;
    unawaited(_submit(query));
  }

  @override
  void dispose() {
    offlineMode.removeListener(_refresh);
    ondeaSearchRequest.removeListener(_searchRequested);
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    _loading.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _offline => offlineMode.value;

  /// The field holds something else than the query whose results show.
  bool get _typing {
    final text = _controller.text.trim();
    return text.isNotEmpty && text != _query && _focus.hasFocus;
  }

  /// Breeze 3.2: a playlist link in [text] is offered for import. A song's
  /// link is searched as before, and nothing is imported offline.
  bool _takeLink(String text) {
    final found = _offline ? null : recognizePlaylistLink(text);
    _link = found == null || found.hasSong ? null : found;
    if (_link == null) return false;
    _debounce?.cancel();
    _request++;
    _suggestionRequest++;
    _loading.value = false;
    setState(() {
      _query = '';
      _suggestions = const [];
      _pending.clear();
    });
    return true;
  }

  void _importLink() {
    final link = _link;
    if (link == null) return;
    _focus.unfocus();
    _controller.clear();
    _onChanged('');
    // The card above the app shows the import.
    OndeaTransfer.instance.submit(link);
  }

  void _onSubmitted(String value) {
    if (_link != null) {
      _importLink();
    } else {
      unawaited(_submit(value));
    }
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final text = value.trim();
    if (_takeLink(text)) return;
    if (text.isEmpty) {
      _request++;
      _suggestionRequest++;
      _loading.value = false;
      setState(() {
        _query = '';
        _suggestions = const [];
        _pending.clear();
      });
      return;
    }
    setState(() {});
    if (_offline) return;
    final id = ++_suggestionRequest;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      List<String> suggestions;
      try {
        suggestions = await widget.sources.suggestions(text);
      } catch (_) {
        suggestions = const [];
      }
      if (!mounted || id != _suggestionRequest) return;
      if (_controller.text.trim() != text) return;
      setState(() => _suggestions = suggestions.take(8).toList());
    });
  }

  /// Searches every source at once; each section appears when its source
  /// answers.
  Future<void> _submit(String value) async {
    final query = value.trim();
    if (query.isEmpty) return;
    if (_controller.text != query) {
      _controller.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
    if (_takeLink(query)) return;
    _debounce?.cancel();
    _suggestionRequest++;
    _focus.unfocus();
    rememberSearch(query);

    final id = ++_request;
    final online = !_offline;
    final sources = widget.sources;
    final serverSearch = online && sources.serversAvailable()
        ? sources.servers
        : null;
    setState(() {
      _query = query;
      // Breeze 2.4: « Paroles » only stays for a phrase.
      if (_filter == SearchFilter.lyrics && !looksLikeLyrics(query)) {
        _filter = SearchFilter.all;
      }
      _suggestions = const [];
      _songs = const [];
      _artists = const [];
      _albums = const [];
      _playlists = const [];
      _radios = const [];
      _free = CatalogueSearchResult.empty;
      _phone = sources.phone(query);
      _servers = const [];
      _pending
        ..clear()
        ..addAll([
          SearchKind.radios,
          if (serverSearch != null) SearchKind.servers,
          if (online) ...[
            SearchKind.songs,
            SearchKind.artists,
            SearchKind.albums,
            SearchKind.playlists,
            if (sources.hasFree) SearchKind.free,
          ],
        ]);
    });
    _loading.value = true;

    Future<void> run<T>(
      SearchKind kind,
      Future<List<T>> Function() source,
      void Function(List<T>) publish,
    ) async {
      List<T> found;
      try {
        found = await source();
      } catch (_) {
        found = <T>[];
      }
      if (!mounted || id != _request) return;
      setState(() {
        publish(found);
        _pending.remove(kind);
      });
      if (_pending.isEmpty) _loading.value = false;
    }

    await Future.wait([
      if (serverSearch != null)
        run<Map>(SearchKind.servers, () => serverSearch(query), (r) {
          _servers = r;
        }),
      run<WorldStation>(
        SearchKind.radios,
        () => sources.radios(query, online: online),
        (r) => _radios = r,
      ),
      if (online) ...[
        run<Map>(SearchKind.songs, () => sources.songs(query), (r) {
          _songs = r;
        }),
        run<Map>(SearchKind.artists, () => sources.artists(query), (r) {
          _artists = r;
        }),
        run<Map>(SearchKind.albums, () => sources.albums(query), (r) {
          _albums = r;
        }),
        run<Map>(SearchKind.playlists, () => sources.playlists(query), (r) {
          _playlists = r;
        }),
        // Breeze 2.1: Musique libre (Audius, Jamendo).
        if (sources.hasFree)
          run<CatalogueSearchResult>(
            SearchKind.free,
            () async => [await sources.free!(query)],
            (r) => _free = r.firstOrNull ?? CatalogueSearchResult.empty,
          ),
      ],
    ]);
  }

  Future<void> _listen() async {
    final strings = SourcesStrings.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final text = await OndeaVoiceSearch.listen(
      languageTag: locale?.toLanguageTag(),
      prompt: strings.voicePrompt,
    );
    if (!mounted) return;
    if (text == null || text.isEmpty) return;
    await _submit(text);
  }

  List<Object> _resultsOf(SearchKind kind) => switch (kind) {
    SearchKind.songs => _songs,
    SearchKind.artists => _artists,
    SearchKind.albums => _albums,
    SearchKind.playlists => _playlists,
    SearchKind.radios => _radios,
    SearchKind.phone => _phone,
    SearchKind.free => [..._free.tracks, ..._free.collections],
    SearchKind.servers => _servers,
  };

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final margin = ongakuPageMargin(context);
    final showSuggestions = _typing && _suggestions.isNotEmpty;
    // While a new query is typed, the last results stay until suggestions
    // arrive.
    final showResults = _query.isNotEmpty && !showSuggestions;

    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _focus.unfocus,
        child: CustomScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: OngakuLargeTitle(
                key: _titleKey,
                title: context.l10n!.search,
              ),
            ),
            PinnedHeaderSliver(
              child: _StatusBarInset(
                scroll: _scroll,
                titleKey: _titleKey,
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(margin, 12, margin, 8),
                          child: OndeaSearchField(
                            controller: _controller,
                            focusNode: _focus,
                            hint: strings.searchHint,
                            loading: _loading,
                            onChanged: _onChanged,
                            onSubmitted: _onSubmitted,
                            trailing: _voice
                                ? IconButton(
                                    key: const ValueKey('ondea-voice-search'),
                                    tooltip: strings.voiceSearch,
                                    onPressed: _listen,
                                    icon: Icon(
                                      FluentIcons.mic_24_regular,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        AnimatedSize(
                          duration: OngakuMotion.medium,
                          curve: OngakuMotion.curve,
                          alignment: Alignment.topCenter,
                          child: showResults
                              ? _FilterChips(
                                  showFree: widget.sources.hasFree,
                                  servers: widget.sources.serversAvailable(),
                                  lyrics: !_offline && looksLikeLyrics(_query),
                                  selected: _filter,
                                  onSelected: (filter) =>
                                      setState(() => _filter = filter),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_offline)
              SliverToBoxAdapter(
                child: _Notice(
                  icon: FluentIcons.wifi_off_24_regular,
                  text: strings.offlineSearch,
                ),
              ),
            if (_link case final link?)
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
                      child: OndeaLinkCard(link: link, onImport: _importLink),
                    ),
                  ),
                ),
              )
            else if (showSuggestions)
              ..._suggestionSlivers(context)
            else if (showResults)
              ..._resultSlivers(context)
            else ...[
              ..._historySlivers(context),
              ..._browseSlivers(context),
            ],
            const SliverMiniPlayerBottomSpace(),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  // Empty field.

  List<Widget> _historySlivers(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return [
      ValueListenableBuilder<List>(
        valueListenable: searchHistoryNotifier,
        builder: (context, history, _) {
          final items = history.take(10).toList();
          if (items.isEmpty) {
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          }
          return SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
            sliver: SliverList.list(
              children: [
                const OngakuSearchHistoryHeader(),
                for (var i = 0; i < items.length; i++)
                  CustomBar(
                    items[i].toString(),
                    FluentIcons.history_24_regular,
                    key: ValueKey('history-${items[i]}'),
                    borderRadius: getItemBorderRadius(i, items.length),
                    onTap: () => _submit(items[i].toString()),
                    onLongPress: () => _confirmForget(context, items[i]),
                  ),
              ],
            ),
          );
        },
      ),
    ];
  }

  Future<void> _confirmForget(BuildContext context, Object? query) async {
    final l10n = context.l10n!;
    final confirmed = await showOndeaDialog<bool>(
      context: context,
      builder: (dialogContext) => ConfirmationDialog(
        confirmationMessage: l10n.removeSearchQueryQuestion,
        submitMessage: l10n.confirm,
        onCancel: () => Navigator.of(dialogContext).pop(false),
        onSubmit: () => Navigator.of(dialogContext).pop(true),
      ),
    );
    if (confirmed ?? false) forgetSearch(query);
  }

  List<Widget> _browseSlivers(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final margin = ongakuPageMargin(context);
    return [
      SliverToBoxAdapter(child: OngakuSectionTitle(title: strings.browse)),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.55,
          ),
          itemCount: radioGenres.length,
          itemBuilder: (context, i) {
            final genre = radioGenres[i];
            final label = strings.genre(genre.tag);
            return _GenreTile(
              genre: genre,
              label: label,
              onTap: () => _submit(label),
            );
          },
        ),
      ),
    ];
  }

  // Typing.

  List<Widget> _suggestionSlivers(BuildContext context) {
    final margin = ongakuPageMargin(context);
    final colorScheme = Theme.of(context).colorScheme;
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: margin - 8, vertical: 4),
        sliver: SliverList.builder(
          itemCount: _suggestions.length,
          itemBuilder: (context, i) {
            final suggestion = _suggestions[i];
            return ListTile(
              key: ValueKey('suggestion-$suggestion'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: Icon(
                FluentIcons.search_24_regular,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              ),
              title: Text(
                suggestion,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16),
              ),
              trailing: IconButton(
                tooltip: suggestion,
                icon: Icon(
                  FluentIcons.arrow_up_left_24_regular,
                  color: colorScheme.onSurface.withValues(alpha: 0.4),
                ),
                onPressed: () {
                  _controller.value = TextEditingValue(
                    text: '$suggestion ',
                    selection: TextSelection.collapsed(
                      offset: suggestion.length + 1,
                    ),
                  );
                  _onChanged(_controller.text);
                },
              ),
              onTap: () => _submit(suggestion),
            );
          },
        ),
      ),
    ];
  }

  // Results.

  List<Widget> _resultSlivers(BuildContext context) {
    // Breeze 2.1: the « Podcasts » chip searches Apple's directory.
    if (_filter == SearchFilter.podcasts) {
      return [PodcastSearchSliver(query: _query)];
    }
    // Breeze 2.4: the « Paroles » chip finds songs from their lyrics.
    if (_filter == SearchFilter.lyrics) {
      return [LyricsSearchSliver(query: _query, search: widget.lyricsSearch)];
    }
    final kind = _filter.kind;
    if (kind != null) return _kindSlivers(context, kind);

    final strings = SourcesStrings.of(context);
    final waiting = _pending.isNotEmpty;
    final nothing = SearchKind.values.every((k) => _resultsOf(k).isEmpty);
    if (nothing) {
      return [
        SliverToBoxAdapter(
          child: waiting ? const _Searching() : _noResultsFor(_query, strings),
        ),
      ];
    }

    // The top result waits for songs and artists, so it does not jump.
    final top =
        _pending.contains(SearchKind.songs) ||
            _pending.contains(SearchKind.artists)
        ? null
        : pickTopResult(
            _query,
            songs: _songs,
            artists: _artists,
            albums: _albums,
            playlists: _playlists,
            radios: _radios,
            phone: _phone,
          );

    return [
      if (top != null)
        SliverToBoxAdapter(
          child: _TopResultCard(
            key: const ValueKey('ondea-top-result'),
            result: top,
            onOpen: () => _openTop(context, top),
          ),
        ),
      ..._songSection(context, SearchKind.songs, _songs, take: 4),
      if (_artists.isNotEmpty) ...[
        _sectionTitle(context, SearchFilter.artists),
        SliverToBoxAdapter(child: _ArtistShelf(artists: _artists)),
      ],
      if (_albums.isNotEmpty) ...[
        _sectionTitle(context, SearchFilter.albums),
        SliverToBoxAdapter(child: _CollectionShelf(items: _albums)),
      ],
      if (_playlists.isNotEmpty) ...[
        _sectionTitle(context, SearchFilter.playlists),
        SliverToBoxAdapter(child: _CollectionShelf(items: _playlists)),
      ],
      // Breeze 2.1: Musique libre (Audius, Jamendo).
      ...freeMusicSearchSlivers(
        context,
        _free,
        preview: true,
        onSeeAll: () => setState(() => _filter = SearchFilter.free),
      ),
      if (_radios.isNotEmpty) ...[
        _sectionTitle(context, SearchFilter.radios),
        StationRowsSliver(stations: _radios.take(3).toList()),
      ],
      ..._songSection(context, SearchKind.phone, _phone, take: 4),
      ..._songSection(context, SearchKind.servers, _servers, take: 4),
      if (waiting) const SliverToBoxAdapter(child: _Searching()),
    ];
  }

  Widget _sectionTitle(BuildContext context, SearchFilter filter) {
    return SliverToBoxAdapter(
      child: OngakuSectionTitle(
        title: filter.labelIn(context),
        onTap: () => setState(() => _filter = filter),
      ),
    );
  }

  List<Widget> _songSection(
    BuildContext context,
    SearchKind kind,
    List<Map> songs, {
    int? take,
  }) {
    if (songs.isEmpty) return const [];
    final margin = ongakuPageMargin(context);
    final shown = take == null ? songs : songs.take(take).toList();
    final filter = switch (kind) {
      SearchKind.phone => SearchFilter.phone,
      SearchKind.servers => SearchFilter.servers,
      _ => SearchFilter.songs,
    };
    return [
      if (take != null) _sectionTitle(context, filter),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: margin),
        sliver: SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (context, i) => SongBar(
            shown[i],
            true,
            key: ValueKey('$kind-$i-${shown[i]['ytid']}'),
            showMusicDuration: true,
            borderRadius: getItemBorderRadius(i, shown.length),
            // Files of the phone (Breeze 2.1: songs of the servers) play
            // as a queue of the matching ones.
            onPlay: kind == SearchKind.phone || kind == SearchKind.servers
                ? () => audioHandler.addPlaylistToQueue(
                    List<Map>.from(songs),
                    replace: true,
                    startIndex: i,
                  )
                : null,
          ),
        ),
      ),
    ];
  }

  List<Widget> _kindSlivers(BuildContext context, SearchKind kind) {
    final strings = SourcesStrings.of(context);
    final margin = ongakuPageMargin(context);
    final items = _resultsOf(kind);
    if (items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: _pending.contains(kind)
              ? const _Searching()
              : _noResultsFor(_query, strings),
        ),
      ];
    }
    const gap = SliverToBoxAdapter(child: SizedBox(height: 12));
    switch (kind) {
      case SearchKind.songs:
      case SearchKind.phone:
      case SearchKind.servers:
        return [gap, ..._songSection(context, kind, items.cast<Map>())];
      case SearchKind.radios:
        return [gap, StationRowsSliver(stations: items.cast<WorldStation>())];
      case SearchKind.free:
        return freeMusicSearchSlivers(context, _free);
      case SearchKind.artists:
        final artists = items.cast<Map>();
        return [
          gap,
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverList.builder(
              itemCount: artists.length,
              itemBuilder: (context, i) => ArtistBar(
                artist: artists[i],
                borderRadius: getItemBorderRadius(i, artists.length),
                onTap: () => _openArtist(context, artists[i]),
              ),
            ),
          ),
        ];
      case SearchKind.albums:
      case SearchKind.playlists:
        final collections = items.cast<Map>();
        return [
          gap,
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,
                childAspectRatio: _tileAspect(context),
              ),
              itemCount: collections.length,
              itemBuilder: (context, i) =>
                  _CollectionTile(item: collections[i]),
            ),
          ),
        ];
    }
  }

  double _tileAspect(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    const width = 170.0;
    final text = scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4 + 10;
    return width / (width + text);
  }

  void _openTop(BuildContext context, TopResult top) {
    final item = top.item;
    switch (top.kind) {
      case SearchKind.songs:
      case SearchKind.free:
        audioHandler.addPlaylistToQueue([item as Map], replace: true);
      case SearchKind.phone:
      case SearchKind.servers:
        final list = top.kind == SearchKind.phone ? _phone : _servers;
        audioHandler.addPlaylistToQueue(
          List<Map>.from(list),
          replace: true,
          startIndex: list.indexOf(item as Map).clamp(0, list.length),
        );
      case SearchKind.artists:
        _openArtist(context, item as Map);
      case SearchKind.albums:
      case SearchKind.playlists:
        _openCollection(context, item as Map);
      case SearchKind.radios:
        playStation(context, item as WorldStation);
    }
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
  if (id.isEmpty || id == 'null') {
    showToast(context, context.l10n!.error);
    return;
  }
  context.push('/home/playlist/$id');
}

/// The pinned search field: once the large title has scrolled away, it
/// moves down out of the status bar, exactly as fast as the page scrolls,
/// so the field itself never jumps.
class _StatusBarInset extends StatelessWidget {
  const _StatusBarInset({
    required this.scroll,
    required this.titleKey,
    required this.color,
    required this.child,
  });

  final ScrollController scroll;
  final GlobalKey titleKey;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).top;
    return ListenableBuilder(
      listenable: scroll,
      builder: (context, child) {
        final title = titleKey.currentContext?.findRenderObject();
        final titleHeight = title is RenderBox && title.hasSize
            ? title.size.height
            : 0.0;
        final offset = scroll.hasClients ? scroll.offset : 0.0;
        final top = (offset - (titleHeight - inset)).clamp(0.0, inset);
        return ColoredBox(
          color: color,
          child: Padding(
            padding: EdgeInsets.only(top: top),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.selected,
    required this.onSelected,
    this.showFree = false,
    this.servers = false,
    this.lyrics = false,
  });

  /// Breeze 2.4: the « Paroles » chip.
  final bool lyrics;

  /// Breeze 2.1: the « Serveurs » chip, once a server is added.
  final bool servers;
  final SearchFilter selected;
  final ValueChanged<SearchFilter> onSelected;

  /// Breeze 2.1: the « Musique libre » chip.
  final bool showFree;

  @override
  Widget build(BuildContext context) {
    final margin = ongakuPageMargin(context);
    return SingleChildScrollView(
      key: const ValueKey('ondea-search-filters'),
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(margin, 0, margin, 10),
      child: Row(
        children: [
          // Breeze 2.4: « Paroles » comes right after « Tout », when the
          // query reads like a phrase of lyrics.
          for (final filter in [
            SearchFilter.all,
            if (lyrics) SearchFilter.lyrics,
            ...SearchFilter.values.where(
              (f) => f != SearchFilter.all && f != SearchFilter.lyrics,
            ),
          ])
            if ((filter != SearchFilter.free || showFree) &&
                (filter != SearchFilter.servers || servers))
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OndeaPill(
                  label: filter.labelIn(context),
                  selected: filter == selected,
                  icon: switch (filter) {
                    SearchFilter.phone => FluentIcons.phone_24_regular,
                    SearchFilter.podcasts => Icons.podcasts_rounded,
                    SearchFilter.servers => FluentIcons.server_24_regular,
                    SearchFilter.lyrics => Icons.lyrics_outlined,
                    _ => null,
                  },
                  onTap: () => onSelected(filter),
                ),
              ),
        ],
      ),
    );
  }
}

/// The best match, as a large card: artwork, kind, title, and a play
/// button for what plays (songs, files, radios).
class _TopResultCard extends StatelessWidget {
  const _TopResultCard({super.key, required this.result, required this.onOpen});

  final TopResult result;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final strings = SourcesStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final item = result.item;

    final String title;
    final String kind;
    String? subtitle;
    Widget artwork;
    var round = false;
    var playable = true;
    switch (result.kind) {
      case SearchKind.radios:
        final station = item as WorldStation;
        title = station.name;
        kind = strings.kindRadio;
        subtitle = station.country;
        artwork = StationLogo(station: station, radius: 0);
      case SearchKind.artists:
        final artist = item as Map;
        title = artist['title']?.toString() ?? '';
        kind = strings.kindArtist;
        artwork = OngakuCoverImage(artist['image']?.toString());
        round = true;
        playable = false;
      case SearchKind.albums:
      case SearchKind.playlists:
        final map = item as Map;
        title = map['title']?.toString() ?? '';
        kind = result.kind == SearchKind.albums
            ? strings.kindAlbum
            : strings.kindPlaylist;
        subtitle = map['artist']?.toString();
        artwork = OngakuCoverImage(map['image']?.toString());
        playable = false;
      case SearchKind.songs:
      case SearchKind.phone:
      case SearchKind.free:
      case SearchKind.servers:
        final song = item as Map;
        title = song['title']?.toString() ?? '';
        kind = result.kind == SearchKind.phone
            ? strings.kindLocal
            : strings.kindSong;
        subtitle = song['artist']?.toString();
        final localArt = song['artworkPath']?.toString();
        artwork = OngakuCoverImage(
          localArt != null && localArt.isNotEmpty
              ? localArt
              : (song['lowResImage'] ?? song['highResImage'])?.toString(),
        );
    }

    final caption = [
      kind,
      if (subtitle != null && subtitle.isNotEmpty) subtitle,
    ].join(' · ');

    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 10),
            child: Text(
              strings.topResult,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          OngakuPressable(
            onTap: onOpen,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 640),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.onSurface.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 96,
                    child: round
                        ? ClipOval(child: artwork)
                        : ClipRSuperellipse(
                            borderRadius: BorderRadius.circular(12),
                            child: artwork,
                          ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 20,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (playable) ...[
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: strings.play,
                      child: OngakuPressable(
                        onTap: onOpen,
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colorScheme.primary,
                          ),
                          child: Icon(
                            FluentIcons.play_24_filled,
                            color: colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ] else
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 28,
                      color: colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistShelf extends StatelessWidget {
  const _ArtistShelf({required this.artists});

  final List<Map> artists;

  @override
  Widget build(BuildContext context) {
    final width = ongakuShelfItemWidth(context, phone: 3.2, wide: 6.2);
    final scaler = MediaQuery.textScalerOf(context);
    return OngakuShelf(
      height: width + 8 + scaler.scale(14) * 1.4 + 6,
      itemWidth: width,
      itemCount: artists.length,
      itemBuilder: (context, i) {
        final artist = artists[i];
        return OngakuSquareTile(
          artwork: ClipOval(
            child: OngakuCoverImage(artist['image']?.toString()),
          ),
          title: artist['title']?.toString() ?? '',
          onTap: () => _openArtist(context, artist),
        );
      },
    );
  }
}

class _CollectionShelf extends StatelessWidget {
  const _CollectionShelf({required this.items});

  final List<Map> items;

  @override
  Widget build(BuildContext context) {
    final width = ongakuShelfItemWidth(context, phone: 2.3, wide: 4.6);
    final scaler = MediaQuery.textScalerOf(context);
    return OngakuShelf(
      height: width + 8 + scaler.scale(14) * 1.4 + scaler.scale(13) * 1.4 + 6,
      itemWidth: width,
      itemCount: items.length,
      itemBuilder: (context, i) => _CollectionTile(item: items[i]),
    );
  }
}

class _CollectionTile extends StatelessWidget {
  const _CollectionTile({required this.item});

  final Map item;

  @override
  Widget build(BuildContext context) {
    return OngakuSquareTile(
      artwork: OngakuCoverImage(item['image']?.toString()),
      title: item['title']?.toString() ?? '',
      subtitle: item['artist']?.toString(),
      onTap: () => _openCollection(context, item),
    );
  }
}

/// A "Browse" tile: the genre's gradient and its name.
class _GenreTile extends StatelessWidget {
  const _GenreTile({
    required this.genre,
    required this.label,
    required this.onTap,
  });

  final RadioGenre genre;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: OngakuPressable(
        onTap: onTap,
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(14),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [genre.from, genre.to],
              ),
            ),
            child: Stack(
              children: [
                // Breeze 2.3: a real picture from what the tile opens; the
                // note only while there is none.
                Positioned.fill(
                  child: BreezeTileArtBackground(
                    request: searchGenreArt(genre.tag),
                    tint: genre.from,
                    fallback: Stack(
                      children: [
                        Positioned(
                          right: -10,
                          bottom: -14,
                          child: Transform.rotate(
                            angle: 0.35,
                            child: Icon(
                              FluentIcons.music_note_2_24_regular,
                              size: 72,
                              color: Colors.white.withValues(alpha: 0.18),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: breezeTileTitleStyle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Searching extends StatelessWidget {
  const _Searching();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, 4, margin, 4),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: colorScheme.onSurface.withValues(alpha: 0.5),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                color: colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Breeze 3.1: no result, as the shared empty state.
Widget _noResultsFor(String query, SourcesStrings strings) => OndeaEmptyMessage(
  icon: FluentIcons.search_24_regular,
  title: strings.noResults(query),
  body: strings.noResultsHint,
);
