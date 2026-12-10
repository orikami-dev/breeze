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
import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/playlists_strings.dart';
import 'package:musify/ongaku/mix/song_mix_actions.dart'
    show saveSongMixPlaylist;
import 'package:musify/ongaku/navigation/ondea_play.dart' show ondeaPlaySongs;
import 'package:musify/ongaku/playlists/phrase_builder.dart';
import 'package:musify/ongaku/playlists/phrase_parser.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart';
import 'package:musify/ongaku/playlists/smart_playlist_page.dart'
    show SmallPill;
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/flutter_toast.dart';

/// Breeze 2.3 « Playlist par phrase »: the listener types what they want,
/// the phone reads it ([parsePlaylistPhrase]), searches, and shows the
/// songs: remove one, « Régénérer », « Lire », « Enregistrer ».

/// Makes the songs of a request (a fake in tests).
typedef PhraseMaker = Future<List<Map<String, dynamic>>> Function(
  PhraseRequest request, {
  Random? random,
  Set<String> avoid,
});

Future<List<Map<String, dynamic>>> _appMaker(
  PhraseRequest request, {
  Random? random,
  Set<String> avoid = const {},
}) {
  TasteProfile? profile;
  try {
    profile = OndeaReco.profile();
  } catch (_) {}
  return buildPhrasePlaylist(
    request,
    library: currentLibraryPool(),
    profile: profile,
    random: random,
    avoid: avoid,
    online: !offlineMode.value,
  );
}

/// Opens the page in the current navigator.
void openPhrasePlaylist(BuildContext context) => unawaited(
  Navigator.of(context).push(
    CupertinoPageRoute<void>(builder: (_) => const OndeaPhrasePlaylistPage()),
  ),
);

class OndeaPhrasePlaylistPage extends StatefulWidget {
  const OndeaPhrasePlaylistPage({super.key, this.make, this.initialPhrase});

  final PhraseMaker? make;
  final String? initialPhrase;

  @override
  State<OndeaPhrasePlaylistPage> createState() =>
      _OndeaPhrasePlaylistPageState();
}

class _OndeaPhrasePlaylistPageState extends State<OndeaPhrasePlaylistPage> {
  late final _field = TextEditingController(text: widget.initialPhrase);
  PhraseRequest? _request;
  List<Map<String, dynamic>> _songs = const [];
  bool _busy = false;
  bool _done = false;
  int _run = 0;
  final _random = Random();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _make({bool again = false}) async {
    final strings = PlaylistsStrings.of(context);
    final phrase = _field.text.trim();
    if (phrase.isEmpty) return;
    FocusScope.of(context).unfocus();
    final request = parsePlaylistPhrase(phrase);
    if (offlineMode.value && !request.libraryOnly) {
      showToast(context, strings.needsConnection, icon: Icons.wifi_off_rounded);
      return;
    }
    final run = ++_run;
    final avoid = again ? {for (final s in _songs) '${s['ytid']}'} : <String>{};
    setState(() {
      _request = request;
      _busy = true;
      _done = false;
      if (!again) _songs = const [];
    });
    List<Map<String, dynamic>> songs;
    try {
      songs = await (widget.make ?? _appMaker)(
        request,
        random: again ? Random(_random.nextInt(1 << 30)) : null,
        avoid: avoid,
      );
    } catch (e) {
      logger.log('Breeze phrase: failed', error: e);
      songs = const [];
    }
    if (!mounted || run != _run) return;
    setState(() {
      _songs = songs;
      _busy = false;
      _done = true;
    });
  }

  void _remove(Map song) {
    HapticFeedback.selectionClick().ignore();
    setState(() {
      _songs = [
        for (final s in _songs)
          if (!identical(s, song)) s,
      ];
    });
  }

  Future<void> _save() async {
    final strings = PlaylistsStrings.of(context);
    final suggested = _field.text.trim();
    final name = await showOndeaDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        initial: suggested.length > 60
            ? suggested.substring(0, 60).trim()
            : suggested,
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    String? id;
    try {
      id = saveSongMixPlaylist(context, name, _songs);
    } catch (e) {
      logger.log('Breeze phrase: save failed', error: e);
    }
    if (!mounted) return;
    if (id == null) {
      showToast(context, strings.saveFailed);
      return;
    }
    final playlistId = id;
    HapticFeedback.lightImpact().ignore();
    showToastWithButton(context, strings.saved, strings.view, () {
      if (!mounted) return;
      Navigator.of(context).push(
        CupertinoPageRoute<void>(
          builder: (_) => PlaylistPage(playlistId: playlistId),
        ),
      );
    }, icon: Icons.playlist_add_check_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final margin = ongakuPageMargin(context);
    final request = _request;

    return Scaffold(
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: OngakuLargeTitle(title: strings.phraseTitle, showBack: true),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 16, margin, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const ValueKey('breeze-phrase-field'),
                    controller: _field,
                    autofocus: widget.initialPhrase == null,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 200,
                    textInputAction: TextInputAction.go,
                    textCapitalization: TextCapitalization.sentences,
                    onSubmitted: (_) => _make(),
                    decoration: InputDecoration(
                      hintText: strings.phraseHint,
                      counterText: '',
                      filled: true,
                      fillColor: colorScheme.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      prefixIcon: Icon(
                        Icons.auto_awesome_rounded,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('breeze-phrase-make'),
                    onPressed: _busy ? null : _make,
                    icon: const Icon(Icons.playlist_play_rounded),
                    label: Text(strings.make),
                  ),
                  if (request == null) ...[
                    const SizedBox(height: 22),
                    Text(
                      strings.phraseExamples.toUpperCase(),
                      style: TextStyle(
                        color: colorScheme.onSurface.withValues(alpha: 0.5),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final example in strings.examples)
                          ActionChip(
                            label: Text(example),
                            onPressed: () {
                              _field.text = example;
                              _make();
                            },
                          ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 16),
                    _Understood(request: request),
                  ],
                ],
              ),
            ),
          ),
          if (_busy)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    const CircularProgressIndicator.adaptive(),
                    const SizedBox(height: 12),
                    Text(strings.making),
                  ],
                ),
              ),
            )
          else if (_done && _songs.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  strings.nothingFound,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ),
            )
          else if (_songs.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(margin, 18, margin, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${strings.songCount(_songs.length)} · '
                      '${strings.totalMinutes(_totalMinutes(_songs))}',
                      style: TextStyle(
                        color: colorScheme.onSurface.withValues(alpha: 0.6),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: margin),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SmallPill(
                      key: const ValueKey('breeze-phrase-play'),
                      icon: Icons.play_arrow_rounded,
                      label: strings.play,
                      onTap: () => ondeaPlaySongs(context, _songs),
                    ),
                    SmallPill(
                      key: const ValueKey('breeze-phrase-again'),
                      icon: Icons.refresh_rounded,
                      label: strings.regenerate,
                      onTap: () => _make(again: true),
                    ),
                    SmallPill(
                      key: const ValueKey('breeze-phrase-save'),
                      icon: Icons.playlist_add_rounded,
                      label: strings.save,
                      onTap: _save,
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin - 8, 10, margin - 8, 0),
              sliver: SliverList.builder(
                itemCount: _songs.length,
                itemBuilder: (context, i) => _SongRow(
                  key: ValueKey('breeze-phrase-song-${_songs[i]['ytid']}'),
                  song: _songs[i],
                  onTap: () => ondeaPlaySongs(context, [
                    ..._songs.skip(i),
                    ..._songs.take(i),
                  ]),
                  onRemove: () => _remove(_songs[i]),
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const OndeaBottomInset(),
        ],
      ),
    );
  }
}

int _totalMinutes(List<Map> songs) {
  var seconds = 0;
  for (final song in songs) {
    final d = song['duration'];
    seconds += d is num ? d.toInt() : int.tryParse('$d') ?? 0;
  }
  return (seconds / 60).round();
}

/// « Compris » : what was read in the phrase, as small chips.
class _Understood extends StatelessWidget {
  const _Understood({required this.request});

  final PhraseRequest request;

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final parts = <(IconData, String)>[
      if (!request.understood) (Icons.search_rounded, strings.plainSearch),
      if (request.libraryOnly)
        (Icons.library_music_rounded, strings.fromLibrary),
      for (final g in request.genres) (Icons.album_rounded, request.labelOf(g)),
      for (final m in request.moods) (Icons.mood_rounded, request.labelOf(m)),
      if (request.language != null)
        (Icons.language_rounded, request.labelOf(request.language!)),
      if (request.decade != null)
        (Icons.history_rounded, strings.decade(request.decade!)),
      if (request.year != null)
        (Icons.history_rounded, request.year.toString()),
      for (final a in request.similarTo)
        (Icons.person_rounded, strings.like(a)),
      for (final a in request.byArtists) (Icons.person_rounded, a),
      if (request.songCount != null)
        (Icons.queue_music_rounded, strings.songCount(request.songCount!)),
      if (request.minutes != null)
        (Icons.timer_outlined, strings.totalMinutes(request.minutes!)),
    ];
    return Semantics(
      container: true,
      label: strings.understood,
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (icon, label) in parts)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 15, color: colorScheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    super.key,
    required this.song,
    required this.onTap,
    required this.onRemove,
  });

  final Map song;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final rawTitle = song['title']?.toString() ?? '';
    final artist = cleanArtistName(song['artist']?.toString() ?? '');
    final title = cleanTrackTitle(rawTitle, artist: artist).title;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 48,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(8),
                child: OngakuCoverImage(
                  (song['lowResImage'] ?? song['image'])?.toString(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? rawTitle : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    artist,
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
            IconButton(
              tooltip: strings.remove,
              onPressed: onRemove,
              icon: Icon(
                Icons.remove_circle_outline_rounded,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final strings = PlaylistsStrings.of(context);
    return AlertDialog(
      icon: Icon(
        Icons.playlist_add_rounded,
        color: Theme.of(context).colorScheme.primary,
        size: 32,
      ),
      title: Text(strings.save),
      content: TextField(
        key: const ValueKey('breeze-phrase-name'),
        controller: _controller,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: strings.name),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          key: const ValueKey('breeze-phrase-name-save'),
          onPressed: _submit,
          child: Text(strings.save),
        ),
      ],
    );
  }
}
