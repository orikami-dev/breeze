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
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart'
    show MusifyQueueSource, OndeaQueueSource;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_actions.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/synced_lyrics_view.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/utilities/mediaitem.dart';

/// How far the progress bar and the remote's ⏪ ⏩ keys move.
const breezeTvSeekStep = Duration(seconds: 10);

/// Opens the TV player over everything.
Future<void> openBreezeTvPlayer(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      // Breeze 3.1.1: the TV's cheap transition, no cross-fade (lot
      // fluidité, BreezeTvMotion).
      transitionDuration: BreezeTvMotion.pageIn,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => const BreezeTvPlayerPage(),
      transitionsBuilder: BreezeTvMotion.transition,
    ),
  );
}

/// What the remote's keys and the player's buttons drive: the audio
/// handler (tests give a recorder).
class BreezeTvTransport {
  const BreezeTvTransport();

  static BreezeTvTransport instance = const BreezeTvTransport();

  bool get playing => audioHandler.playbackState.valueOrNull?.playing ?? false;

  Future<void> play() => audioHandler.play();
  Future<void> pause() => audioHandler.pause();
  Future<void> next() => audioHandler.skipToNext();
  Future<void> previous() => audioHandler.skipToPrevious();

  /// Plays [song], with the rest of [list] after it when given (OK on a
  /// card, « Lire » in the action list).
  Future<void> playSong(Map song, {List<Map>? list, int index = 0}) {
    if (list == null || list.isEmpty) {
      return audioHandler.addPlaylistToQueue([song], replace: true);
    }
    return audioHandler.playPlaylistSong(
      playlist: {'title': song['title'], 'list': list},
      songIndex: index.clamp(0, list.length - 1),
    );
  }

  /// Breeze 3.1: « Lire » and « Aléatoire » of a TV page: all of [songs]
  /// (those that can play), from the first or shuffled.
  Future<void> playAll(List<Map> songs, {bool shuffle = false}) async {
    final list = [
      for (final song in songs)
        if ((song['ytid']?.toString() ?? '').isNotEmpty) song,
    ];
    if (list.isEmpty) return;
    if (!shuffle) return playSong(list.first, list: list);
    await audioHandler.addPlaylistToQueue(list, replace: true, shuffle: true);
  }

  /// Moves the song playing by [by] (the progress bar, ⏪ ⏩).
  Future<void> seekBy(Duration by) async {
    final player = audioHandler.audioPlayer;
    final duration = player.duration;
    var target = player.position + by;
    if (target < Duration.zero) target = Duration.zero;
    if (duration != null && target > duration) target = duration;
    await audioHandler.seek(target);
  }
}

/// Moves the song playing by [by].
Future<void> breezeTvSeekBy(Duration by) =>
    BreezeTvTransport.instance.seekBy(by);

enum _Panel { none, lyrics, queue }

enum _Zone { panel, progress, buttons }

/// Breeze 3.0 (tv10): the player on a TV. Full screen on the song's
/// blurred artwork: the artwork, the title and the artist, the progress
/// bar (Left and Right move 10 s while it has the remote), and one row of
/// large round buttons: Précédent, Lecture/Pause (the remote starts there),
/// Suivant, J'aime, Paroles, File d'attente. The lyrics and the queue open
/// as a large panel beside the artwork; Back closes the panel, then the
/// player.
class BreezeTvPlayerPage extends StatefulWidget {
  const BreezeTvPlayerPage({super.key, this.queue = const MusifyQueueSource()});

  final OndeaQueueSource queue;

  @override
  State<BreezeTvPlayerPage> createState() => _BreezeTvPlayerPageState();
}

class _BreezeTvPlayerPageState extends State<BreezeTvPlayerPage> {
  static const _buttonCount = 6;
  static const _playIndex = 1;

  final _buttons = [
    for (var i = 0; i < _buttonCount; i++)
      FocusNode(debugLabel: 'Breeze TV player button $i'),
  ];
  final _progress = FocusNode(debugLabel: 'Breeze TV progress');
  final _lyrics = FocusNode(debugLabel: 'Breeze TV lyrics');
  final _queueRows = <int, FocusNode>{};
  final _queueScroll = ScrollController();
  final _lyricsKey = GlobalKey();

  _Panel _panel = _Panel.none;
  int _button = _playIndex;
  int _queueIndex = 0;

  @override
  void initState() {
    super.initState();
    for (final (i, node) in _buttons.indexed) {
      node.addListener(() {
        if (node.hasFocus) _button = i;
      });
    }
  }

  @override
  void dispose() {
    for (final node in [..._buttons, ..._queueRows.values]) {
      node.dispose();
    }
    _progress.dispose();
    _lyrics.dispose();
    _queueScroll.dispose();
    super.dispose();
  }

  FocusNode _queueNode(int index) =>
      _queueRows[index] ??= FocusNode(debugLabel: 'Breeze TV queue $index')
        ..addListener(() {
          if (_queueRows[index]?.hasFocus ?? false) _queueIndex = index;
        });

  _Zone? get _zone {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return null;
    if (_buttons.contains(focused)) return _Zone.buttons;
    if (focused == _progress) return _Zone.progress;
    if (focused == _lyrics || _queueRows.containsValue(focused)) {
      return _Zone.panel;
    }
    return null;
  }

  void _focusButtons() => _buttons[_button].requestFocus();

  void _focusPanel() {
    switch (_panel) {
      case _Panel.none:
        return;
      case _Panel.lyrics:
        _lyrics.requestFocus();
      case _Panel.queue:
        if (_queueCount > 0) {
          _focusQueue(_queueIndex.clamp(0, _queueCount - 1));
        }
    }
  }

  void _focusQueue(int index) {
    final node = _queueNode(index);
    _queueIndex = index;
    if (node.context != null) {
      node.requestFocus();
    } else if (_queueScroll.hasClients) {
      _queueScroll.jumpTo(
        (index * _QueueRow.extent).clamp(
          0.0,
          _queueScroll.position.maxScrollExtent,
        ),
      );
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && node.context != null) node.requestFocus();
      });
    }
  }

  void _togglePanel(_Panel panel) {
    setState(() => _panel = _panel == panel ? _Panel.none : panel);
    if (_panel == _Panel.queue) {
      _queueIndex = (widget.queue.currentIndex + 1).clamp(0, 1 << 20);
    }
  }

  /// Scrolls the lyrics by a quarter of their height (plain lyrics do not
  /// move by themselves). False at the end.
  bool _scrollLyrics(bool down) {
    ScrollableState? scrollable;
    void visit(Element element) {
      if (scrollable != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        scrollable = element.state as ScrollableState;
        return;
      }
      element.visitChildElements(visit);
    }

    final root = _lyricsKey.currentContext;
    if (root is Element) root.visitChildElements(visit);
    final position = scrollable?.position;
    if (position == null) return false;
    final step = position.viewportDimension / 4;
    final target = (position.pixels + (down ? step : -step)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 1) return false;
    position.animateTo(
      target,
      duration: OngakuMotion.medium,
      curve: OngakuMotion.curve,
    );
    return true;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final left = key == LogicalKeyboardKey.arrowLeft;
    final right = key == LogicalKeyboardKey.arrowRight;
    final up = key == LogicalKeyboardKey.arrowUp;
    final down = key == LogicalKeyboardKey.arrowDown;
    if (!left && !right && !up && !down) return KeyEventResult.ignored;
    switch (_zone) {
      case _Zone.buttons:
        if (left && _button > 0) _buttons[_button - 1].requestFocus();
        if (right && _button < _buttonCount - 1) {
          _buttons[_button + 1].requestFocus();
        }
        if (up) _progress.requestFocus();
      case _Zone.progress:
        if (left) unawaited(breezeTvSeekBy(-breezeTvSeekStep));
        if (right) unawaited(breezeTvSeekBy(breezeTvSeekStep));
        if (up) _focusPanel();
        if (down) _focusButtons();
      case _Zone.panel:
        if (_panel == _Panel.lyrics) {
          if (up) _scrollLyrics(false);
          if (down && !_scrollLyrics(true)) _progress.requestFocus();
        } else {
          final count = _queueCount;
          if (up && _queueIndex > 0) _focusQueue(_queueIndex - 1);
          if (down) {
            if (_queueIndex < count - 1) {
              _focusQueue(_queueIndex + 1);
            } else {
              _progress.requestFocus();
            }
          }
        }
      case null:
        _focusButtons();
    }
    return KeyEventResult.handled;
  }

  int _queueCount = 0;

  void _back() {
    if (_panel != _Panel.none) {
      final button = _panel == _Panel.lyrics ? 4 : 5;
      setState(() => _panel = _Panel.none);
      _buttons[button].requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.valueOrNull,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && (route?.isCurrent ?? false)) {
              Navigator.of(context).maybePop();
            }
          });
          return const ColoredBox(color: Colors.black);
        }
        return PopScope(
          canPop: _panel == _Panel.none,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Theme(
            data: Theme.of(context).copyWith(
              brightness: Brightness.dark,
              colorScheme: Theme.of(context).colorScheme
                  .copyWith(brightness: Brightness.dark),
            ),
            child: Material(
              color: Colors.black,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _onKey,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _Backdrop(item: item),
                    _content(context, item),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _content(BuildContext context, MediaItem item) {
    final media = MediaQuery.of(context);
    final tv = TvStrings.of(context);
    final side = _panel != _Panel.none;
    final art = side ? 150.0 : 260.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        BreezeTv.safeHorizontal + 8 + media.padding.left,
        BreezeTv.safeVertical + 6,
        BreezeTv.safeHorizontal + 8 + media.padding.right,
        BreezeTv.safeVertical,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              children: [
                AnimatedContainer(
                  duration: OngakuMotion.medium,
                  curve: OngakuMotion.curve,
                  width: side ? 200 : art,
                  child: side
                      ? _SideInfo(item: item, size: art)
                      : _Artwork(item: item, size: art),
                ),
                const SizedBox(width: 48),
                Expanded(
                  child: switch (_panel) {
                    _Panel.none => _Titles(item: item),
                    _Panel.lyrics => _LyricsPanel(
                      key: _lyricsKey,
                      focusNode: _lyrics,
                      empty: tv.noLyrics,
                    ),
                    _Panel.queue => _QueuePanel(
                      source: widget.queue,
                      nodeOf: _queueNode,
                      controller: _queueScroll,
                      title: tv.upNext,
                      onCount: (count) => _queueCount = count,
                    ),
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _ProgressBar(focusNode: _progress, hint: tv.seekHint),
          const SizedBox(height: 18),
          _buttonsRow(context, item, tv),
        ],
      ),
    );
  }

  Widget _buttonsRow(BuildContext context, MediaItem item, TvStrings tv) {
    final id = item.extras?['ytid']?.toString();
    final isRadio = item.extras?['isLive'] == true;
    return SizedBox(
      height: 92 + 14 + BreezeTvRoundButton.labelHeight,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BreezeTvRoundButton(
            key: const ValueKey('breeze-tv-player-previous'),
            focusNode: _buttons[0],
            icon: Icons.skip_previous_rounded,
            label: tv.previous,
            onTap: BreezeTvTransport.instance.previous,
          ),
          const SizedBox(width: 30),
          StreamBuilder<bool>(
            stream: audioHandler.playbackState.map((s) => s.playing).distinct(),
            initialData: audioHandler.playbackState.valueOrNull?.playing,
            builder: (context, snapshot) {
              final playing = snapshot.data ?? false;
              return BreezeTvRoundButton(
                key: const ValueKey('breeze-tv-player-play'),
                focusNode: _buttons[1],
                autofocus: true,
                size: 92,
                icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                label: playing ? tv.pause : tv.play,
                onTap: playing
                    ? BreezeTvTransport.instance.pause
                    : BreezeTvTransport.instance.play,
              );
            },
          ),
          const SizedBox(width: 30),
          BreezeTvRoundButton(
            key: const ValueKey('breeze-tv-player-next'),
            focusNode: _buttons[2],
            icon: Icons.skip_next_rounded,
            label: tv.next,
            onTap: BreezeTvTransport.instance.next,
          ),
          const SizedBox(width: 30),
          ListenableBuilder(
            listenable: isRadio ? userLikedRadioStations : userLikedSongsList,
            builder: (context, _) {
              final liked =
                  id != null &&
                  (isRadio ? isRadioStationLiked(id) : isSongAlreadyLiked(id));
              return BreezeTvRoundButton(
                key: const ValueKey('breeze-tv-player-like'),
                focusNode: _buttons[3],
                icon: liked ? Icons.star_rounded : Icons.star_outline_rounded,
                label: tv.like,
                active: liked,
                onTap: id == null
                    ? null
                    : () async {
                        unawaited(HapticFeedback.selectionClick());
                        if (isRadio) {
                          await (liked
                              ? removeRadioStationFromLiked(id)
                              : addRadioStationToLiked(id));
                        } else {
                          await updateSongLikeStatus(
                            id,
                            !liked,
                            songData: mediaItemToMap(item),
                          );
                        }
                      },
              );
            },
          ),
          const SizedBox(width: 30),
          BreezeTvRoundButton(
            key: const ValueKey('breeze-tv-player-lyrics'),
            focusNode: _buttons[4],
            icon: Icons.lyrics_rounded,
            label: tv.lyrics,
            active: _panel == _Panel.lyrics,
            onTap: () => _togglePanel(_Panel.lyrics),
          ),
          const SizedBox(width: 30),
          BreezeTvRoundButton(
            key: const ValueKey('breeze-tv-player-queue'),
            focusNode: _buttons[5],
            icon: Icons.queue_music_rounded,
            label: tv.queue,
            active: _panel == _Panel.queue,
            onTap: () => _togglePanel(_Panel.queue),
          ),
        ],
      ),
    );
  }
}

/// The song's artwork, blurred and darkened, under the whole player.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final art =
        item.extras?['lowResImage']?.toString() ?? item.artUri?.toString();
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (art != null && art.isNotEmpty)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 60,
                sigmaY: 60,
                tileMode: TileMode.clamp,
              ),
              child: Transform.scale(scale: 1.2, child: OngakuCoverImage(art)),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x80000000),
                  Color(0xB0000000),
                  Color(0xE0000000),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.item, required this.size});

  final MediaItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [
            BoxShadow(
              color: Color(0x80000000),
              blurRadius: 40,
              offset: Offset(0, 18),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: OngakuCoverImage(item.artUri?.toString()),
        ),
      ),
    );
  }
}

/// Title, artist and album, large.
class _Titles extends StatelessWidget {
  const _Titles({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    final album = item.album;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tv.nowPlaying.toUpperCase(),
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            color: Color.lerp(primary, Colors.white, 0.35),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 44,
            height: 1.08,
            fontWeight: FontWeight.w800,
            letterSpacing: -1.2,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          item.artist ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 26,
            fontWeight: FontWeight.w600,
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
        if (album != null && album.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            album,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 20,
              color: Colors.white.withValues(alpha: 0.55),
            ),
          ),
        ],
      ],
    );
  }
}

/// Beside a panel: the artwork, smaller, with the title under it.
class _SideInfo extends StatelessWidget {
  const _SideInfo({required this.item, required this.size});

  final MediaItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Breeze 3.0.3: the artwork gives way when the title takes two
        // lines of large text (it overflowed the column on a 540 dp TV).
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: size, maxHeight: size),
            child: _Artwork(item: item, size: size),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
        Text(
          item.artist ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 17,
            color: Colors.white.withValues(alpha: 0.7),
          ),
        ),
      ],
    );
  }
}

/// A large pane of dark glass, outlined while it has the remote.
class _Pane extends StatelessWidget {
  const _Pane({super.key, required this.focused, required this.child});

  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: OngakuMotion.quick,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: focused
              ? Colors.white.withValues(alpha: 0.85)
              : Colors.white.withValues(alpha: 0.12),
          width: focused ? 3 : 1,
        ),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(25), child: child),
    );
  }
}

class _LyricsPanel extends StatefulWidget {
  const _LyricsPanel({super.key, required this.focusNode, required this.empty});

  final FocusNode focusNode;
  final String empty;

  @override
  State<_LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<_LyricsPanel> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    breezeTvMarkSelfDrawn(widget.focusNode);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: _Pane(
        key: const ValueKey('breeze-tv-player-lyrics-panel'),
        focused: _focused,
        child: const SyncedLyricsView(
          fontSize: 32,
          padding: EdgeInsets.fromLTRB(36, 30, 36, 30),
        ),
      ),
    );
  }
}

class _QueuePanel extends StatelessWidget {
  const _QueuePanel({
    required this.source,
    required this.nodeOf,
    required this.controller,
    required this.title,
    required this.onCount,
  });

  final OndeaQueueSource source;
  final FocusNode Function(int index) nodeOf;
  final ScrollController controller;
  final String title;
  final ValueChanged<int> onCount;

  @override
  Widget build(BuildContext context) {
    return _Pane(
      key: const ValueKey('breeze-tv-player-queue-panel'),
      focused: false,
      child: StreamBuilder<List<Map>>(
        stream: source.queue,
        builder: (context, snapshot) {
          final queue = snapshot.data ?? const <Map>[];
          final current = source.currentIndex;
          final upcoming = [for (var i = current + 1; i < queue.length; i++) i];
          onCount(queue.length);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 8),
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: controller,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  itemExtent: _QueueRow.extent,
                  itemCount: queue.length,
                  itemBuilder: (context, index) => _QueueRow(
                    song: queue[index],
                    focusNode: nodeOf(index),
                    played: index < current,
                    playing: index == current,
                    onTap: () => source.play(index),
                    onMenu: () => showBreezeTvActions(
                      context,
                      title: queue[index]['title']?.toString() ?? '',
                      subtitle: queue[index]['artist']?.toString(),
                      artwork: breezeTvSongArt(queue[index]),
                      actions: breezeTvSongActions(
                        context,
                        queue[index],
                        list: queue,
                        index: index,
                      ),
                    ),
                    upcoming: upcoming.contains(index),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.song,
    required this.focusNode,
    required this.played,
    required this.playing,
    required this.upcoming,
    required this.onTap,
    required this.onMenu,
  });

  static const extent = 78.0;

  final Map song;
  final FocusNode focusNode;
  final bool played;
  final bool playing;
  final bool upcoming;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return BreezeTvPressable(
      focusNode: focusNode,
      onTap: onTap,
      onMenu: onMenu,
      onFocusChange: (focused) {
        if (focused) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.4,
            duration: OngakuMotion.quick,
          );
        }
      },
      builder: (context, focused) => AnimatedContainer(
        duration: OngakuMotion.quick,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: focused
              ? Colors.white
              : Colors.white.withValues(alpha: playing ? 0.12 : 0),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Opacity(
          opacity: played && !focused ? 0.5 : 1,
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                  dimension: 54,
                  child: breezeTvSongArt(song),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song['title']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: focused ? Colors.black : Colors.white,
                      ),
                    ),
                    Text(
                      song['artist']?.toString() ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        color: (focused ? Colors.black : Colors.white)
                            .withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
              if (playing)
                Icon(
                  Icons.graphic_eq_rounded,
                  color: focused ? primary : Colors.white,
                  size: 26,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The progress bar: Left and Right move 10 s while it has the remote.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.focusNode, required this.hint});

  final FocusNode focusNode;
  final String hint;

  static String _time(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    breezeTvMarkSelfDrawn(focusNode);
    final primary = Theme.of(context).colorScheme.primary;
    return Focus(
      key: const ValueKey('breeze-tv-player-progress'),
      focusNode: focusNode,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasPrimaryFocus;
          return StreamBuilder<PositionData>(
            stream: audioHandler.positionDataStream,
            builder: (context, snapshot) {
              final data = snapshot.data;
              final position = data?.position ?? Duration.zero;
              final duration = data?.duration ?? Duration.zero;
              final value = duration.inMilliseconds <= 0
                  ? 0.0
                  : (position.inMilliseconds / duration.inMilliseconds).clamp(
                      0.0,
                      1.0,
                    );
              final style = TextStyle(
                fontFamily: 'Inter',
                fontSize: 17,
                fontWeight: FontWeight.w600,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
                color: Colors.white.withValues(alpha: 0.75),
              );
              return Column(
                children: [
                  AnimatedContainer(
                    duration: OngakuMotion.quick,
                    height: focused ? 14 : 8,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(8),
                      border: focused
                          ? Border.all(color: Colors.white, width: 2)
                          : null,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      // The bar's full height: Align alone would give the
                      // fill no height at all.
                      child: FractionallySizedBox(
                        widthFactor: value,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: focused ? primary : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(_time(position), style: style),
                      Expanded(
                        child: AnimatedOpacity(
                          opacity: focused ? 1 : 0,
                          duration: OngakuMotion.quick,
                          child: Text(
                            hint,
                            textAlign: TextAlign.center,
                            style: style,
                          ),
                        ),
                      ),
                      Text(
                        duration == Duration.zero ? '--:--' : _time(duration),
                        style: style,
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
