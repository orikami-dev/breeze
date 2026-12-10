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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/podcast_strings.dart';
import 'package:musify/ongaku/navigation/ondea_skeleton.dart' show OndeaNotice;
import 'package:musify/ongaku/podcasts/podcast_client.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/podcasts/podcast_widgets.dart';
import 'package:musify/ongaku/search/search_field.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/widgets/mini_player_bottom_space.dart';

String? _deviceCountry() =>
    WidgetsBinding.instance.platformDispatcher.locale.countryCode;

/// Library > Podcasts: a search of Apple's directory, a show added by its
/// link, the new episodes of the subscriptions, the subscriptions, and
/// the popular shows of the phone's country.
class PodcastsPage extends StatefulWidget {
  const PodcastsPage({super.key, this.directory});

  /// Apple's directory; the app's own by default (tests pass theirs).
  final PodcastDirectory? directory;

  @override
  State<PodcastsPage> createState() => _PodcastsPageState();
}

class _PodcastsPageState extends State<PodcastsPage> {
  final _library = PodcastLibrary.instance;
  final _search = TextEditingController();
  String _query = '';
  late Future<List<PodcastDirectoryEntry>> _top = _loadTop();

  PodcastDirectory get _directory =>
      widget.directory ?? PodcastDirectory.shared;

  Future<List<PodcastDirectoryEntry>> _loadTop() async {
    if (offlineMode.value) return const [];
    try {
      return await _directory.top(countryCode: _deviceCountry());
    } catch (_) {
      return const [];
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _library.open();
      if (!mounted || offlineMode.value) return;
      unawaited(_library.refreshSubscriptions());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _top = _loadTop());
    await _library.refreshSubscriptions(maxAge: Duration.zero);
  }

  @override
  Widget build(BuildContext context) {
    final strings = PodcastStrings.of(context);
    final margin = ongakuPageMargin(context);
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListenableBuilder(
          listenable: Listenable.merge([_library, _library.progressChanges]),
          builder: (context, _) => CustomScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverToBoxAdapter(
                child: OngakuLargeTitle(
                  title: strings.podcasts,
                  showBack: Navigator.of(context).canPop(),
                  trailing: IconButton(
                    key: const ValueKey('podcast-add-link'),
                    tooltip: strings.addByLink,
                    onPressed: () => addPodcastByLink(context),
                    icon: Icon(
                      FluentIcons.link_24_regular,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 14, margin, 0),
                  child: OndeaSearchField(
                    controller: _search,
                    hint: strings.searchHint,
                    onChanged: (text) {
                      if (text.trim().isEmpty && _query.isNotEmpty) {
                        setState(() => _query = '');
                      }
                    },
                    onSubmitted: (text) => setState(() => _query = text.trim()),
                  ),
                ),
              ),
              if (_query.isNotEmpty)
                PodcastSearchSliver(query: _query)
              else
                ..._librarySlivers(context, strings),
              const SliverMiniPlayerBottomSpace(),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _librarySlivers(BuildContext context, PodcastStrings strings) {
    final margin = ongakuPageMargin(context);
    final subscriptions = _library.subscriptions;
    final fresh = _library.newEpisodes(limit: 15);
    final width = podcastTileWidth(context);
    return [
      if (subscriptions.isEmpty)
        SliverToBoxAdapter(
          child: OndeaNotice(
            icon: Icons.podcasts_rounded,
            title: strings.empty,
            message: strings.emptyHint,
          ),
        )
      else ...[
        SliverToBoxAdapter(
          child: OngakuSectionTitle(title: strings.newEpisodes),
        ),
        if (fresh.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: margin),
              child: Text(
                strings.noNewEpisodes,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.6),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverList.separated(
              itemCount: fresh.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, i) => PodcastEpisodeRow(
                episode: fresh[i].episode,
                show: fresh[i].show,
                showName: true,
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: OngakuSectionTitle(title: strings.subscriptions),
        ),
        SliverToBoxAdapter(
          child: OngakuShelf(
            height: podcastShelfHeight(context, width),
            itemWidth: width,
            itemCount: subscriptions.length,
            itemBuilder: (context, i) =>
                PodcastShowTile(show: subscriptions[i]),
          ),
        ),
      ],
      SliverToBoxAdapter(
        child: FutureBuilder<List<PodcastDirectoryEntry>>(
          future: _top,
          builder: (context, snapshot) {
            final top = snapshot.data ?? const [];
            if (top.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OngakuSectionTitle(title: strings.popular),
                OngakuShelf(
                  height: podcastShelfHeight(context, width),
                  itemWidth: width,
                  itemCount: top.length,
                  itemBuilder: (context, i) => PodcastEntryTile(entry: top[i]),
                ),
              ],
            );
          },
        ),
      ),
    ];
  }
}

final _appleId = RegExp(r'/id(\d{4,12})(?:[/?#]|$)');

/// « Ajouter par lien »: a feed's address (or an Apple Podcasts link),
/// read at once; the show is subscribed and opened.
Future<void> addPodcastByLink(BuildContext context) async {
  final strings = PodcastStrings.of(context);
  final controller = TextEditingController();
  final text = await showOndeaDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(strings.addByLink),
      content: TextField(
        key: const ValueKey('podcast-link-field'),
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.url,
        autocorrect: false,
        decoration: InputDecoration(hintText: strings.linkHint),
        onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: Text(strings.add),
        ),
      ],
    ),
  );
  // Not disposed here: the dialog still shows it while it closes.
  if (text == null || !context.mounted) return;
  var link = text.trim();
  if (link.isEmpty) return;
  if (!link.contains('://')) link = 'https://$link';
  final uri = podcastUrl(link);
  if (uri == null) {
    PodcastActions.current.toast(context, strings.notFeed);
    return;
  }
  try {
    PodcastShow? directory;
    var feedUrl = uri.toString();
    final apple = _appleId.firstMatch(uri.path);
    if (uri.host.endsWith('apple.com') && apple != null) {
      directory = await PodcastDirectory.shared.lookup(
        int.parse(apple.group(1)!),
        countryCode: _deviceCountry(),
      );
      if (directory == null) throw const PodcastException(PodcastError.notFeed);
      feedUrl = directory.feedUrl;
    }
    final library = PodcastLibrary.instance;
    final feed = await library.refresh(feedUrl, directory: directory);
    if (feed == null) throw const PodcastException(PodcastError.notFeed);
    library.subscribe(feed.show);
    if (!context.mounted) return;
    PodcastActions.current.toast(context, strings.subscribed);
    unawaited(openPodcastShow(context, feed.show));
  } catch (e) {
    if (context.mounted) showPodcastError(context, e);
  }
}

/// A show's page: artwork, name, author, description, Lire and S'abonner,
/// then its episodes, newest first. The feed is read again on opening.
class PodcastShowPage extends StatefulWidget {
  const PodcastShowPage({super.key, required this.show});

  final PodcastShow show;

  @override
  State<PodcastShowPage> createState() => _PodcastShowPageState();
}

class _PodcastShowPageState extends State<PodcastShowPage> {
  final _library = PodcastLibrary.instance;
  Object? _error;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    await _library.open();
    if (!mounted) return;
    if (offlineMode.value) {
      if (_library.feedOf(widget.show.feedUrl) == null) {
        setState(() => _error = const PodcastException(PodcastError.network));
      }
      return;
    }
    setState(() => _error = null);
    try {
      await _library.refresh(
        widget.show.feedUrl,
        maxAge: const Duration(minutes: 5),
        directory: widget.show,
      );
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _toggleSubscription(PodcastShow show) {
    final strings = PodcastStrings.of(context);
    if (_library.isSubscribed(show.feedUrl)) {
      _library.unsubscribe(show.feedUrl);
      PodcastActions.current.toast(context, strings.unsubscribed);
    } else {
      _library.subscribe(show);
      PodcastActions.current.toast(context, strings.subscribed);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: _library,
        builder: (context, _) {
          final feed = _library.feedOf(widget.show.feedUrl);
          final show =
              feed?.show ?? _library.showOf(widget.show.feedUrl) ?? widget.show;
          return RefreshIndicator(
            onRefresh: () async {
              try {
                await _library.refresh(show.feedUrl, directory: widget.show);
                if (mounted) setState(() => _error = null);
              } catch (e) {
                if (mounted) showPodcastError(this.context, e);
              }
            },
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(child: _header(context, show, feed)),
                ..._episodes(context, show, feed),
                const SliverMiniPlayerBottomSpace(),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _header(
    BuildContext context,
    PodcastShow show,
    CachedPodcastFeed? feed,
  ) {
    final strings = PodcastStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final size = MediaQuery.sizeOf(context);
    final art = (size.shortestSide * 0.5).clamp(130.0, 280.0);
    final subscribed = _library.isSubscribed(show.feedUrl);
    final description = show.description;
    final next = _nextEpisode(feed);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin,
        MediaQuery.paddingOf(context).top + 8,
        margin,
        0,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            children: [
              const OngakuBackButton(),
              const SizedBox(height: 4),
              Container(
                width: art,
                height: art,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: PodcastArtwork(url: show.artwork, radius: 18),
              ),
              const SizedBox(height: 20),
              Text(
                show.title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  height: 1.15,
                  color: colorScheme.onSurface,
                ),
              ),
              if (show.author != null) ...[
                const SizedBox(height: 6),
                Text(
                  show.author!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: colorScheme.primary),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('podcast-play'),
                      onPressed: next == null
                          ? null
                          : () => PodcastActions.current.play(next, show),
                      icon: const Icon(FluentIcons.play_24_filled, size: 20),
                      label: Text(
                        next != null && _library.progressOf(next.key).started
                            ? strings.resume
                            : strings.play,
                      ),
                      style: _buttonStyle(
                        colorScheme.primary,
                        colorScheme.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('podcast-subscribe'),
                      onPressed: () => _toggleSubscription(show),
                      icon: Icon(
                        subscribed ? Icons.check_rounded : Icons.add_rounded,
                        size: 20,
                      ),
                      label: Text(
                        subscribed ? strings.unsubscribe : strings.subscribe,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: _buttonStyle(
                        colorScheme.onSurface.withValues(alpha: 0.08),
                        colorScheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
              if (description != null) ...[
                const SizedBox(height: 18),
                GestureDetector(
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        description,
                        maxLines: _expanded ? 40 : 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.35,
                          color: colorScheme.onSurface.withValues(alpha: 0.72),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _expanded ? strings.less : strings.more,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  ButtonStyle _buttonStyle(Color background, Color foreground) =>
      FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: background,
        foregroundColor: foreground,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );

  /// The episode « Lire » plays: one started, else the newest not heard,
  /// else the newest.
  PodcastEpisode? _nextEpisode(CachedPodcastFeed? feed) {
    final episodes = feed?.episodes ?? const <PodcastEpisode>[];
    if (episodes.isEmpty) return null;
    for (final e in episodes.take(30)) {
      if (_library.progressOf(e.key).started) return e;
    }
    for (final e in episodes) {
      if (!_library.progressOf(e.key).played) return e;
    }
    return episodes.first;
  }

  List<Widget> _episodes(
    BuildContext context,
    PodcastShow show,
    CachedPodcastFeed? feed,
  ) {
    final strings = PodcastStrings.of(context);
    final margin = ongakuPageMargin(context);
    final muted = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.6);
    final episodes = feed?.episodes ?? const <PodcastEpisode>[];
    final loading = _library.isRefreshing(show.feedUrl);
    return [
      SliverToBoxAdapter(
        child: OngakuSectionTitle(
          title: feed == null
              ? strings.episodes
              : '${strings.episodes} · ${episodes.length}',
        ),
      ),
      if (episodes.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: margin, vertical: 12),
            child: loading || (feed == null && _error == null)
                ? const Center(child: CircularProgressIndicator())
                : Column(
                    children: [
                      Text(
                        _error == null
                            ? strings.noEpisodes
                            : _errorText(strings, _error!),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: muted),
                      ),
                      if (_error != null && !offlineMode.value)
                        TextButton(
                          onPressed: _load,
                          child: Text(strings.refresh),
                        ),
                    ],
                  ),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          sliver: SliverList.separated(
            itemCount: episodes.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) =>
                PodcastEpisodeRow(episode: episodes[i], show: show),
          ),
        ),
      // The feed only answers over plain HTTP (https was tried first).
      if (feed != null && feed.show.feedUrl.startsWith('http:'))
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
            child: Text(
              strings.plainHttp,
              key: const ValueKey('podcast-plain-http'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ),
        ),
      if (episodes.length >= podcastMaxEpisodes)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
            child: Text(
              strings.feedCut,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ),
        ),
    ];
  }

  String _errorText(PodcastStrings strings, Object error) => switch (error) {
    PodcastException(error: PodcastError.notFeed) => strings.notFeed,
    _ => offlineMode.value ? strings.offline : strings.unreachable,
  };
}

/// A charted show: its feed is looked up in Apple's directory first.
class PodcastEntryLoader extends StatefulWidget {
  const PodcastEntryLoader({super.key, required this.entry});

  final PodcastDirectoryEntry entry;

  @override
  State<PodcastEntryLoader> createState() => _PodcastEntryLoaderState();
}

class _PodcastEntryLoaderState extends State<PodcastEntryLoader> {
  late final Future<PodcastShow?> _show = PodcastDirectory.shared.lookup(
    widget.entry.itunesId,
    countryCode: _deviceCountry(),
  );

  @override
  Widget build(BuildContext context) {
    final strings = PodcastStrings.of(context);
    return FutureBuilder<PodcastShow?>(
      future: _show,
      builder: (context, snapshot) {
        final show = snapshot.data;
        if (show != null) {
          return PodcastShowPage(
            show: show.copyWith(
              artwork: show.artwork ?? widget.entry.artwork,
              author: show.author ?? widget.entry.author,
            ),
          );
        }
        final done = snapshot.connectionState == ConnectionState.done;
        return Scaffold(
          body: Padding(
            padding: EdgeInsets.fromLTRB(
              ongakuPageMargin(context),
              MediaQuery.paddingOf(context).top + 8,
              ongakuPageMargin(context),
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OngakuBackButton(),
                const SizedBox(height: 48),
                Center(
                  child: done
                      ? Text(
                          snapshot.error is PodcastException &&
                                  (snapshot.error! as PodcastException).error ==
                                      PodcastError.busy
                              ? strings.busy
                              : strings.unreachable,
                          textAlign: TextAlign.center,
                        )
                      : const CircularProgressIndicator(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
