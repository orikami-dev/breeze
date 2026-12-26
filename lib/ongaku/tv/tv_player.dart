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
import 'package:musify/ongaku/l10n/tv_player_strings.dart';
import 'package:musify/ongaku/l10n/tv_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart'
    show MusifyQueueSource, OndeaQueueSource;
import 'package:musify/ongaku/tv/tv_capabilities.dart';
import 'package:musify/ongaku/tv/tv_cirrus.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/tv/tv_player_layout.dart';
import 'package:musify/ongaku/tv/tv_player_panels.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/utilities/mediaitem.dart';

/// How far the progress bar and the remote's ⏪ ⏩ keys move.
const breezeTvSeekStep = Duration(seconds: 10);

/// Opens the TV player over everything: a short fade in, a plain cut out
/// (Breeze 3.1.1: two pages blended for long is costly on a TV's GPU).
/// Already open, it stays as it is.
Future<void> openBreezeTvPlayer(BuildContext context) {
  if (_route?.isActive ?? false) return Future<void>.value();
  final route = PageRouteBuilder<void>(
    // Breeze 3.1.1: the TV's cheap transition, no cross-fade (lot
    // fluidité, BreezeTvMotion).
    transitionDuration: BreezeTvMotion.pageIn,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => const BreezeTvPlayerPage(),
    transitionsBuilder: BreezeTvMotion.transition,
  );
  _route = route;
  return Navigator.of(context, rootNavigator: true).push(route);
}

Route<void>? _route;

/// Breeze 3.3 (Orikami, 2026-12-26: « ouvre automatiquement le lecteur
/// lorsqu'un titre est sélectionné »): on a TV, a song, an album, a mix or a
/// station that starts because somebody chose it opens the player; Back goes
/// back to where the remote was. Called by the audio handler when a new
/// queue starts (the next song of a queue does not come here). Nothing on a
/// phone, nor while the app is in the background.
void breezePlaybackChosen() {
  if (!BreezeTv.active.value) return;
  final state = WidgetsBinding.instance.lifecycleState;
  if (state != null && state != AppLifecycleState.resumed) return;
  final context = NavigationManager.parentNavigatorKey.currentContext;
  if (context == null) return;
  unawaited(openBreezeTvPlayer(context));
}

/// What the remote's keys and the player's buttons drive, and what the
/// player shows: the audio handler (tests give a recorder).
class BreezeTvTransport {
  const BreezeTvTransport();

  static BreezeTvTransport instance = const BreezeTvTransport();

  bool get playing => audioHandler.playbackState.valueOrNull?.playing ?? false;

  /// Breeze 3.1.1: the song playing, and its changes.
  MediaItem? get item => audioHandler.mediaItem.valueOrNull;
  Stream<MediaItem?> get items => audioHandler.mediaItem;

  /// Breeze 3.1.1: playing or paused, as it changes.
  Stream<bool> get playingChanges =>
      audioHandler.playbackState.map((s) => s.playing).distinct();

  /// Breeze 3.1.1: the position (a few times a second while playing).
  Stream<PositionData> get positions => audioHandler.positionDataStream;
  PositionData get position => audioHandler.currentPositionData;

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

enum _Zone { buttons, progress, lyrics, queue }

/// Breeze 3.1.1 (lot lecteur): the player on a TV, a 10-foot layout inside
/// the safe area (5 % of each side).
///
/// * No panel: the artwork and, beside it, the song, the progress bar and
///   the buttons, centred.
/// * With panels: the player column on the left (artwork, song, progress,
///   buttons) and the lyrics and the queue on the right, both at once by
///   default, one above the other on a 960 x 540 dp TV, side by side on a
///   wider one. « Paroles » and « File d'attente » show or hide each; the
///   choice is kept ([BreezeTvPanels]).
///
/// The remote: the buttons (Précédent, Lecture/Pause where it starts,
/// Suivant, Favori, Clip with Cirrus installed, Paroles, File d'attente),
/// Up for the progress bar
/// (Left/Right: 10 s), Right from the last button into the panels; in the
/// lyrics Up/Down scroll (Down at their end, or Right: the queue), in the
/// queue Up/Down move, OK plays, OK held (or the menu key) opens the row's
/// actions; Left goes back to the buttons.
/// Back: from a panel to the buttons, then closes the player. The media
/// keys work everywhere (`BreezeTvLayer`).
///
/// Cheap to draw: no blur (the backdrop is the cover decoded at 24 px and
/// stretched), images decoded at their size, no animation but the focus.
class BreezeTvPlayerPage extends StatefulWidget {
  const BreezeTvPlayerPage({super.key, this.queue = const MusifyQueueSource()});

  final OndeaQueueSource queue;

  @override
  State<BreezeTvPlayerPage> createState() => _BreezeTvPlayerPageState();
}

class _BreezeTvPlayerPageState extends State<BreezeTvPlayerPage> {
  static const _buttonCount = 7;
  static const _playIndex = 1;
  static const _clipIndex = 4;
  static const _lyricsIndex = 5;
  static const _queueIndex = 6;

  final _buttons = [
    for (var i = 0; i < _buttonCount; i++)
      FocusNode(debugLabel: 'Breeze TV player button $i'),
  ];
  final _progress = FocusNode(debugLabel: 'Breeze TV progress');
  final _lyrics = FocusNode(debugLabel: 'Breeze TV lyrics');
  final _queueRows = <int, FocusNode>{};
  final _queueScroll = ScrollController();
  final _lyricsKey = GlobalKey<BreezeTvLyricsPanelState>();

  late BreezeTvPanels _panels = BreezeTvPanels.load();
  BreezeTvPanelArrangement _arrangement = BreezeTvPanelArrangement.stacked;
  int _button = _playIndex;
  int _queueRow = 0;
  int _rows = 0;
  double _queueExtent = 60;

  BreezeTvTransport get _transport => BreezeTvTransport.instance;

  @override
  void initState() {
    super.initState();
    for (final (i, node) in _buttons.indexed) {
      node.addListener(() {
        if (node.hasFocus) _button = i;
      });
    }
    // Breeze 3.3: Cirrus may have been installed since the app started.
    unawaited(BreezeTvCapabilities.refresh());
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

  FocusNode _queueNode(int row) =>
      _queueRows[row] ??= FocusNode(debugLabel: 'Breeze TV queue $row')
        ..addListener(() {
          if (_queueRows[row]?.hasFocus ?? false) _queueRow = row;
        });

  _Zone? get _zone {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null) return null;
    if (_buttons.contains(focused)) return _Zone.buttons;
    if (focused == _progress) return _Zone.progress;
    if (focused == _lyrics) return _Zone.lyrics;
    if (_queueRows.containsValue(focused)) return _Zone.queue;
    return null;
  }

  void _focusButtons() => _buttons[_button].requestFocus();

  /// Breeze 3.3: the button beside the one in focus ([by]: -1 or 1), over
  /// « Clip » without Cirrus. False at the end of the row.
  bool _focusBeside(int by) {
    var button = _button + by;
    if (button == _clipIndex && !BreezeTvCapabilities.clips.value) button += by;
    if (button < 0 || button >= _buttonCount) return false;
    _buttons[button].requestFocus();
    return true;
  }

  /// Breeze 3.3: « Clip »: [item]'s video in Cirrus, or why there is none.
  Future<void> _openClip(MediaItem item) async {
    final answer = await BreezeTvClips.instance.open(item);
    if (!mounted) return;
    final strings = TvPlayerStrings.of(context);
    final text = switch (answer) {
      BreezeClipAnswer.opened || BreezeClipAnswer.dropped => null,
      BreezeClipAnswer.none => strings.clipNone,
      BreezeClipAnswer.limited => strings.clipLimited,
      BreezeClipAnswer.failed => strings.clipFailed,
    };
    if (text == null) return;
    showOndeaBanner(Overlay.of(context, rootOverlay: true), text);
  }

  void _focusQueue(int row) {
    if (_rows <= 0) return;
    row = row.clamp(0, _rows - 1);
    final node = _queueNode(row);
    _queueRow = row;
    if (node.context != null) {
      node.requestFocus();
      _reveal(row);
      return;
    }
    // Not built yet (a long queue is built lazily): scroll there first.
    _reveal(row);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
  }

  /// Keeps queue row [row] in view, by whole rows, with a row of context
  /// above and below it when the panel shows three rows or more.
  void _reveal(int row) {
    if (!_queueScroll.hasClients) return;
    final position = _queueScroll.position;
    final extent = _queueExtent;
    final count = (position.viewportDimension / extent).round().clamp(1, 999);
    final context = count >= 3 ? 1 : 0;
    var first = (position.pixels / extent).round();
    if (row - context < first) first = row - context;
    if (row + context > first + count - 1) first = row + context - count + 1;
    final target = (first * extent).clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() >= 1) _queueScroll.jumpTo(target);
  }

  /// Right from the last button: the first panel shown.
  void _enterPanels() {
    if (_panels.lyrics) {
      _lyrics.requestFocus();
    } else if (_panels.queue) {
      _focusQueue(_queueRow);
    }
  }

  void _toggle({bool? lyrics, bool? queue}) {
    final panels = _panels.copyWith(
      lyrics: lyrics == null ? null : !_panels.lyrics,
      queue: queue == null ? null : !_panels.queue,
    );
    setState(() => _panels = panels);
    unawaited(panels.save());
    // The layout changed around the button: give it the remote again.
    final button = _buttons[lyrics != null ? _lyricsIndex : _queueIndex];
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) button.requestFocus();
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final left = key == LogicalKeyboardKey.arrowLeft;
    final right = key == LogicalKeyboardKey.arrowRight;
    final up = key == LogicalKeyboardKey.arrowUp;
    final down = key == LogicalKeyboardKey.arrowDown;
    if (!left && !right && !up && !down) return KeyEventResult.ignored;
    final stacked =
        _panels.both && _arrangement == BreezeTvPanelArrangement.stacked;
    final columns =
        _panels.both && _arrangement == BreezeTvPanelArrangement.columns;
    switch (_zone) {
      case _Zone.buttons:
        if (left) _focusBeside(-1);
        if (right && !_focusBeside(1)) _enterPanels();
        if (up) _progress.requestFocus();
      case _Zone.progress:
        if (left) unawaited(breezeTvSeekBy(-breezeTvSeekStep));
        if (right) unawaited(breezeTvSeekBy(breezeTvSeekStep));
        if (down) _focusButtons();
      case _Zone.lyrics:
        final lyrics = _lyricsKey.currentState;
        if (up) lyrics?.scroll(false);
        if (down && !(lyrics?.scroll(true) ?? false) && stacked) {
          _focusQueue(0);
        }
        if (left) _focusButtons();
        // The queue, beside or below: the lyrics can be long to scroll.
        if (right && _panels.queue) _focusQueue(_queueRow);
      case _Zone.queue:
        if (up) {
          if (_queueRow > 0) {
            _focusQueue(_queueRow - 1);
          } else if (stacked) {
            _lyrics.requestFocus();
          }
        }
        if (down && _queueRow < _rows - 1) _focusQueue(_queueRow + 1);
        if (left) columns ? _lyrics.requestFocus() : _focusButtons();
      case null:
        _focusButtons();
    }
    return KeyEventResult.handled;
  }

  /// Back: from a panel to the buttons, else the player closes.
  void _back() {
    switch (_zone) {
      case _Zone.lyrics || _Zone.queue:
        _focusButtons();
      case _Zone.buttons || _Zone.progress || null:
        Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final transport = _transport;
    return StreamBuilder<MediaItem?>(
      stream: transport.items,
      initialData: transport.item,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && (route?.isCurrent ?? false)) {
              Navigator.of(context).pop();
            }
          });
          return const ColoredBox(color: Colors.black);
        }
        return PopScope(
          canPop: false,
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
                    BreezeTvPlayerBackdrop(
                      url:
                          item.extras?['lowResImage']?.toString() ??
                          item.artUri?.toString(),
                    ),
                    LayoutBuilder(
                      builder: (context, box) {
                        final geometry = BreezeTvPlayerGeometry.of(
                          box.biggest,
                          padding: MediaQuery.paddingOf(context),
                        );
                        _arrangement = geometry.arrangement;
                        return Padding(
                          padding: geometry.safe,
                          child: _panels.any
                              ? _withPanels(context, item, geometry)
                              : _alone(context, item, geometry),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// No panel: the artwork, and the song and its controls beside it.
  Widget _alone(
    BuildContext context,
    MediaItem item,
    BreezeTvPlayerGeometry geometry,
  ) {
    final content = geometry.content;
    final art = [
      content.height * 0.74,
      content.width * 0.4,
      360.0,
    ].reduce((a, b) => a < b ? a : b);
    final info = (content.width - art - 44).clamp(0.0, 460.0);
    return Center(
      child: Row(
        key: const ValueKey('breeze-tv-player-alone'),
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: art,
            child: BreezeTvArt(item.artUri?.toString(), radius: 22),
          ),
          const SizedBox(width: 44),
          SizedBox(
            width: info,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Titles(item: item, large: true),
                const SizedBox(height: 22),
                _ProgressBar(
                  focusNode: _progress,
                  hint: TvStrings.of(context).seekHint,
                ),
                const SizedBox(height: 14),
                _buttonsRow(context, item),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// With panels: the player column on the left, the panels on the right.
  Widget _withPanels(
    BuildContext context,
    MediaItem item,
    BreezeTvPlayerGeometry geometry,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: geometry.side,
          child: Column(
            key: const ValueKey('breeze-tv-player-column'),
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The artwork gives way to large text.
              Flexible(
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: BreezeTvArt(item.artUri?.toString(), radius: 18),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _Titles(item: item, large: false),
              const SizedBox(height: 14),
              _ProgressBar(
                focusNode: _progress,
                hint: TvStrings.of(context).seekHint,
              ),
              const SizedBox(height: 12),
              _buttonsRow(context, item),
            ],
          ),
        ),
        const SizedBox(width: breezeTvPanelGap),
        Expanded(child: _panelsArea(context, item, geometry.arrangement)),
      ],
    );
  }

  Widget _panelsArea(
    BuildContext context,
    MediaItem item,
    BreezeTvPanelArrangement arrangement,
  ) {
    final transport = _transport;
    final stacked = arrangement == BreezeTvPanelArrangement.stacked;
    final lyrics = _panels.lyrics
        ? BreezeTvLyricsPanel(
            key: _lyricsKey,
            item: item,
            focusNode: _lyrics,
            positions: transport.positions,
            position: () => transport.position.position,
            fontSize: _panels.both && !stacked ? 22 : 24,
          )
        : null;
    final queue = _panels.queue
        ? BreezeTvQueuePanel(
            source: widget.queue,
            nodeOf: _queueNode,
            controller: _queueScroll,
            onLayout: (rows, extent) {
              _rows = rows;
              _queueExtent = extent;
            },
          )
        : null;
    if (lyrics == null) return queue!;
    if (queue == null) return lyrics;
    const gap = SizedBox.square(dimension: breezeTvPanelGap * 0.6);
    return Flex(
      key: ValueKey('breeze-tv-player-panels-${arrangement.name}'),
      direction: stacked ? Axis.vertical : Axis.horizontal,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(flex: stacked ? 11 : 3, child: lyrics),
        gap,
        Expanded(flex: stacked ? 9 : 2, child: queue),
      ],
    );
  }

  Widget _buttonsRow(BuildContext context, MediaItem item) {
    final tv = TvStrings.of(context);
    final transport = _transport;
    final id = item.extras?['ytid']?.toString();
    final isRadio = item.extras?['isLive'] == true;
    const gap = SizedBox(width: 8);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TvButton(
            key: const ValueKey('breeze-tv-player-previous'),
            focusNode: _buttons[0],
            labelAlignment: Alignment.centerLeft,
            icon: Icons.skip_previous_rounded,
            label: tv.previous,
            onTap: transport.previous,
          ),
          gap,
          StreamBuilder<bool>(
            stream: transport.playingChanges,
            initialData: transport.playing,
            builder: (context, snapshot) {
              final playing = snapshot.data ?? false;
              return _TvButton(
                key: const ValueKey('breeze-tv-player-play'),
                focusNode: _buttons[_playIndex],
                autofocus: true,
                size: 54,
                icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                label: playing ? tv.pause : tv.play,
                onTap: playing ? transport.pause : transport.play,
              );
            },
          ),
          gap,
          _TvButton(
            key: const ValueKey('breeze-tv-player-next'),
            focusNode: _buttons[2],
            icon: Icons.skip_next_rounded,
            label: tv.next,
            onTap: transport.next,
          ),
          const SizedBox(width: 16),
          ListenableBuilder(
            listenable: isRadio ? userLikedRadioStations : userLikedSongsList,
            builder: (context, _) {
              final liked =
                  id != null &&
                  (isRadio ? isRadioStationLiked(id) : isSongAlreadyLiked(id));
              return _TvButton(
                key: const ValueKey('breeze-tv-player-like'),
                focusNode: _buttons[3],
                size: 40,
                icon: liked ? Icons.star_rounded : Icons.star_outline_rounded,
                label: tv.like,
                active: liked,
                onTap: id == null
                    ? null
                    : () async {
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
          // Breeze 3.3 (Orikami, 2026-12-26: « la partie clip de breeze
          // viendrait de cirrus »).
          ListenableBuilder(
            listenable: Listenable.merge([
              BreezeTvCapabilities.clips,
              BreezeTvClips.instance.searching,
            ]),
            builder: (context, _) {
              if (!BreezeTvCapabilities.clips.value) {
                return const SizedBox.shrink();
              }
              final strings = TvPlayerStrings.of(context);
              final searching = BreezeTvClips.instance.searching.value;
              return Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _TvButton(
                  key: const ValueKey('breeze-tv-player-clip'),
                  focusNode: _buttons[_clipIndex],
                  size: 40,
                  icon: searching
                      ? Icons.hourglass_top_rounded
                      : Icons.music_video_rounded,
                  label: searching ? strings.clipSearching : strings.clip,
                  onTap: () => unawaited(_openClip(item)),
                ),
              );
            },
          ),
          gap,
          _TvButton(
            key: const ValueKey('breeze-tv-player-lyrics'),
            focusNode: _buttons[_lyricsIndex],
            size: 40,
            icon: Icons.lyrics_rounded,
            label: tv.lyrics,
            active: _panels.lyrics,
            onTap: () => _toggle(lyrics: true),
          ),
          gap,
          _TvButton(
            key: const ValueKey('breeze-tv-player-queue'),
            focusNode: _buttons[_queueIndex],
            labelAlignment: Alignment.centerRight,
            size: 40,
            icon: Icons.queue_music_rounded,
            label: tv.queue,
            active: _panels.queue,
            onTap: () => _toggle(queue: true),
          ),
        ],
      ),
    );
  }
}

/// A round button of the player: white in focus (a little larger), lit
/// in the theme's colour while on (lyrics shown, song in the favourites),
/// its label under it while it has the remote. No shadow, no animation.
class _TvButton extends StatelessWidget {
  const _TvButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.focusNode,
    this.size = 44,
    this.active = false,
    this.autofocus = false,
    this.labelAlignment = Alignment.center,
  });

  /// The tallest button: every button is centred in this height, so the
  /// labels line up.
  static const double cell = 54;

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final FocusNode focusNode;
  final double size;
  final bool active;
  final bool autofocus;

  /// Where the label sits under the button (the row's ends keep it inside).
  final Alignment labelAlignment;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final labelHeight = MediaQuery.textScalerOf(context).scale(15) * 1.35;
    return BreezeTvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: onTap,
      semanticLabel: label,
      builder: (context, focused) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: cell,
            child: Center(
              child: Transform.scale(
                scale: focused ? 1.12 : 1,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: focused
                        ? Colors.white
                        : Colors.white.withValues(alpha: active ? 0.24 : 0.12),
                    border: Border.all(
                      color: active && !focused
                          ? primary.withValues(alpha: 0.9)
                          : Colors.white.withValues(alpha: focused ? 0 : 0.16),
                      width: active && !focused ? 2 : 1,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: size * 0.5,
                    color: focused
                        ? (active ? primary : Colors.black)
                        : active
                        ? Color.lerp(primary, Colors.white, 0.25)
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // The label does not widen the button: it may pass its sides.
          SizedBox(
            width: size,
            height: labelHeight,
            child: OverflowBox(
              maxWidth: 220,
              alignment: labelAlignment,
              child: focused
                  ? Text(
                      label,
                      key: const ValueKey('breeze-tv-player-label'),
                      maxLines: 1,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// The song: title, artist (and album, with the room).
class _Titles extends StatelessWidget {
  const _Titles({required this.item, required this.large});

  final MediaItem item;

  /// Beside the large artwork, without panels.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final tv = TvStrings.of(context);
    final primary = Theme.of(context).colorScheme.primary;
    final album = item.album;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (large) ...[
          Text(
            tv.nowPlaying.toUpperCase(),
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: Color.lerp(primary, Colors.white, 0.35),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          item.title,
          key: const ValueKey('breeze-tv-player-title'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: large ? 32 : 22,
            height: 1.12,
            fontWeight: FontWeight.w800,
            letterSpacing: large ? -0.8 : -0.4,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          item.artist ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: large ? 22 : 17,
            fontWeight: FontWeight.w600,
            color: Colors.white.withValues(alpha: 0.78),
          ),
        ),
        if (large && album != null && album.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            album,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 17,
              color: Colors.white.withValues(alpha: 0.55),
            ),
          ),
        ],
      ],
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
    final transport = BreezeTvTransport.instance;
    return Focus(
      key: const ValueKey('breeze-tv-player-progress'),
      focusNode: focusNode,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasPrimaryFocus;
          return RepaintBoundary(
            child: StreamBuilder<PositionData>(
              stream: transport.positions,
              initialData: transport.position,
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
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                  color: Colors.white.withValues(alpha: 0.75),
                );
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 12,
                      child: Center(
                        child: Container(
                          height: focused ? 12 : 6,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(6),
                            border: focused
                                ? Border.all(color: Colors.white, width: 2)
                                : null,
                          ),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            // The bar's full height: Align alone would give
                            // the fill no height at all.
                            child: FractionallySizedBox(
                              widthFactor: value,
                              heightFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: focused ? primary : Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(_time(position), style: style),
                        Expanded(
                          child: Text(
                            focused ? hint : '',
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: style,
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
            ),
          );
        },
      ),
    );
  }
}
