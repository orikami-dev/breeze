/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/cast/cast_binding.dart';
import 'package:musify/ongaku/ensemble/ensemble_widgets.dart'
    show BreezeEnsembleButton; // Breeze 3.0
import 'package:musify/ongaku/gestes/double_tap_like.dart';
import 'package:musify/ongaku/gestes/gesture_settings.dart';
import 'package:musify/ongaku/invite/guest_widgets.dart';
import 'package:musify/ongaku/l10n/fold_strings.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/l10n/podcast_strings.dart';
import 'package:musify/ongaku/layout/adaptive.dart' show foldSplitFrom;
import 'package:musify/ongaku/lecteur/fold_layout.dart';
import 'package:musify/ongaku/lecteur/player_controls.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart' show fetchTimedLyrics;
import 'package:musify/ongaku/navigation/ondea_links.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart'
    show isPodcastSongId;
import 'package:musify/ongaku/podcasts/podcast_playback.dart' show podcastSkip;
import 'package:musify/ongaku/podcasts/podcast_widgets.dart'
    show PodcastSkipGlyph;
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart' show openBreezeTvPlayer;
import 'package:musify/ongaku/video/clip_video.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/ongaku/video/radio_live_button.dart';
import 'package:musify/ongaku/visuel/animated_artwork.dart';
import 'package:musify/ongaku/widgets/artwork_background.dart';
import 'package:musify/ongaku/widgets/glass_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_mini_player.dart'
    show MiniPlayPauseButton;
import 'package:musify/ongaku/widgets/swipe_to_skip.dart';
import 'package:musify/ongaku/widgets/synced_lyrics_view.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/marquee.dart';
import 'package:musify/widgets/song_artwork.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

/// Opens the player: full screen on phones, a panel on the right of open
/// foldables and tablets (Apple Music on Android). Breeze 2.1: it grows out
/// of the mini player, which hides meanwhile (OndeaPlayerMorph).
Future<void> openOngakuNowPlaying(BuildContext context) {
  // Breeze 3.0: on a TV, the remote-first player (lib/ongaku/tv/).
  if (BreezeTv.active.value) return openBreezeTvPlayer(context);
  HapticFeedback.lightImpact();
  return Navigator.of(context, rootNavigator: true).push(
    OndeaPlayerRoute(
      reduced: OngakuMotion.reduced(context),
      builder: (_) => const OngakuNowPlayingPage(),
    ),
  );
}

/// Open foldables, tablets and desktops show the player as a side panel.
bool usesPlayerPanel(Size size) => size.width >= 600 && size.height >= 480;

/// The fold of a foldable half opened like a laptop or standing on a table
/// (flex or tabletop posture), or a physical hinge: a horizontal line across
/// the screen. Null when the screen is flat or the fold is vertical.
Rect? tabletopHinge(MediaQueryData media) {
  final split = foldSplitFrom(media.displayFeatures, media.size);
  return split == null || split.isSideBySide ? null : split.bounds;
}

const _white = Colors.white;
Color _whiteA(double a) => Colors.white.withValues(alpha: a);

enum _View { artwork, lyrics, queue }

class OngakuNowPlayingPage extends StatefulWidget {
  const OngakuNowPlayingPage({super.key});

  @override
  State<OngakuNowPlayingPage> createState() => _OngakuNowPlayingPageState();
}

class _OngakuNowPlayingPageState extends State<OngakuNowPlayingPage> {
  _View _phoneView = _View.artwork;
  bool _panelLyrics = false;
  bool _panelQueue = true;

  // The lyrics card stays built once opened, so it reopens at once.
  bool _lyricsBuilt = false;

  // Breeze 2.4: open foldables and tablets show the lyrics and the queue
  // in cards of their own beside the player (lecteur/fold_layout.dart);
  // what shows is remembered.
  FoldPlayerPrefs _fold = FoldPlayerPrefs.load();
  late final _foldSplit = ValueNotifier<double>(_fold.split);
  bool _foldDragging = false;
  late bool _foldLyricsBuilt = _fold.lyrics;

  // The background rests while the music is paused.
  late final Stream<bool> _playing = audioHandler.playbackState
      .map((s) => s.playing)
      .distinct();
  StreamSubscription<MediaItem?>? _prefetch;

  @override
  void initState() {
    super.initState();
    // Lyrics are looked up as soon as a song plays, before they are asked.
    _prefetch = audioHandler.mediaItem.listen((item) {
      if (item != null) fetchTimedLyrics(item).ignore();
    });
  }

  @override
  void dispose() {
    _prefetch?.cancel();
    _foldSplit.dispose();
    super.dispose();
  }

  void _setFold(FoldPlayerPrefs prefs) {
    setState(() {
      _fold = prefs;
      if (prefs.lyrics) _foldLyricsBuilt = true;
    });
    unawaited(prefs.save());
  }

  /// The lyrics or queue button of the wide player: hides its card when it
  /// shows, else shows it (and brings its tab to the front).
  void _toggleFoldCard(FoldTab card, {required bool visible}) {
    final lyrics = card == FoldTab.lyrics;
    if (visible) {
      _setFold(
        lyrics ? _fold.copyWith(lyrics: false) : _fold.copyWith(queue: false),
      );
    } else {
      _setFold(
        lyrics
            ? _fold.copyWith(lyrics: true, tab: card)
            : _fold.copyWith(queue: true, tab: card),
      );
    }
  }

  void _toggleLyrics(bool panel) => setState(() {
    if (panel) {
      _panelLyrics = !_panelLyrics;
      _lyricsBuilt = true;
    } else {
      _phoneView = _phoneView == _View.lyrics ? _View.artwork : _View.lyrics;
    }
  });

  void _toggleQueue(bool panel) => setState(() {
    if (panel) {
      _panelQueue = !_panelQueue;
    } else {
      _phoneView = _phoneView == _View.queue ? _View.artwork : _View.queue;
    }
  });

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)!;

    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.valueOrNull,
      builder: (context, snapshot) {
        final metadata = snapshot.data;
        if (metadata == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && route.isCurrent) Navigator.of(context).maybePop();
          });
          return const SizedBox.shrink();
        }
        // Half folded: artwork or lyrics above the hinge, controls and
        // queue below it.
        final hinge = tabletopHinge(MediaQuery.of(context));
        if (hinge != null) {
          return _buildTabletop(context, metadata, hinge);
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final panel = usesPlayerPanel(constraints.biggest);
            return panel
                ? _buildPanel(context, metadata, constraints)
                : _buildPhone(context, metadata);
          },
        );
      },
    );
  }

  // ------------------------------------------------------------ phone

  Widget _buildPhone(BuildContext context, MediaItem metadata) {
    final padding = MediaQuery.paddingOf(context);

    final content = Column(
      children: [
        SizedBox(height: padding.top + 8),
        const _Grabber(),
        // Breeze 2.5: « Invité » while guest mode is on.
        const BreezeGuestChip(
          onArtwork: true,
          margin: EdgeInsets.only(bottom: 6),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: OngakuMotion.slow,
            switchInCurve: OngakuMotion.curve,
            switchOutCurve: OngakuMotion.curveIn,
            // Lyrics and queue rise out of the controls, inside the
            // player; the artwork settles back in.
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(
                  begin: child.key == const ValueKey('art')
                      ? Offset.zero
                      : const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(a),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.95, end: 1).animate(a),
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              ),
            ),
            child: switch (_phoneView) {
              _View.artwork => _PhoneArtworkView(
                key: const ValueKey('art'),
                metadata: metadata,
                onLyrics: () => _toggleLyrics(false),
              ),
              _View.lyrics => Column(
                key: const ValueKey('lyrics'),
                children: [
                  _CompactHeader(metadata: metadata),
                  const Expanded(
                    child: SyncedLyricsView(
                      fontSize: 28,
                      padding: EdgeInsets.fromLTRB(28, 0, 28, 0),
                    ),
                  ),
                ],
              ),
              _View.queue => Column(
                key: const ValueKey('queue'),
                children: [
                  _CompactHeader(metadata: metadata),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 4, 24, 0),
                    child: _ModeChips(),
                  ),
                  const Expanded(child: OndeaQueueView(showAutoplay: false)),
                ],
              ),
            },
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 28),
          child: _ProgressBar(),
        ),
        const SizedBox(height: 6),
        const _TransportControls(size: 46),
        const SizedBox(height: 10),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 28),
          child: Column(children: [_VolumeBar(), OndeaOutputCaption()]),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _BottomButtons(
            metadata: metadata,
            lyricsOn: _phoneView == _View.lyrics,
            queueOn: _phoneView == _View.queue,
            onLyrics: () => _toggleLyrics(false),
            onQueue: () => _toggleQueue(false),
          ),
        ),
        SizedBox(height: padding.bottom + 14),
      ],
    );

    return _sheet(context, metadata, content);
  }

  /// The full screen player: it grows out of the mini player when it
  /// opens, and shrinks back into it, following the finger, to close.
  Widget _sheet(BuildContext context, MediaItem metadata, Widget content) {
    final size = MediaQuery.sizeOf(context);
    return OndeaPlayerMorph(
      metadata: metadata,
      target: Offset.zero & size,
      radius: BorderRadius.zero,
      movingRadius: BorderRadius.circular(28),
      // The frame blurs the page behind it, once for all its layers.
      backdropBlur: 28,
      background: ArtworkBackground(
        translucent: true,
        blur: false,
        playing: _playing,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: _white),
          child: content,
        ),
      ),
    );
  }

  // ------------------------------------------------------------ tabletop

  Widget _buildTabletop(BuildContext context, MediaItem metadata, Rect hinge) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final wide = size.width >= 600;

    final top = AnimatedSwitcher(
      duration: OngakuMotion.slow,
      switchInCurve: OngakuMotion.curve,
      switchOutCurve: OngakuMotion.curveIn,
      child: _panelLyrics
          ? SyncedLyricsView(
              key: const ValueKey('lyrics'),
              fontSize: wide ? 30 : 26,
              padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
            )
          : Padding(
              key: const ValueKey('art'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(child: _BigArtwork(metadata: metadata)),
            ),
    );

    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _TitleArtist(metadata: metadata)),
            const SizedBox(width: 8),
            _StarButton(metadata: metadata),
            const SizedBox(width: 8),
            _MoreButton(metadata: metadata),
          ],
        ),
        const SizedBox(height: 8),
        const _ProgressBar(),
        const SizedBox(height: 2),
        const _TransportControls(size: 40),
        const OndeaOutputCaption(),
        const SizedBox(height: 10),
        _BottomButtons(
          metadata: metadata,
          lyricsOn: _panelLyrics,
          queueOn: _panelQueue,
          onLyrics: () => _toggleLyrics(true),
          onQueue: () => _toggleQueue(true),
        ),
      ],
    );

    final queue = AnimatedSwitcher(
      duration: OngakuMotion.medium,
      transitionBuilder: (child, a) =>
          OndeaGlassReveal(animation: a, child: child),
      child: _panelQueue
          ? const Column(
              key: ValueKey('queue'),
              children: [
                _ModeChips(),
                SizedBox(height: 8),
                Expanded(
                  child: OndeaQueueView(dense: true, showAutoplay: false),
                ),
              ],
            )
          : const SizedBox.shrink(),
    );

    final bottom = wide
        ? Row(
            children: [
              Expanded(
                flex: 5,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: controls,
                  ),
                ),
              ),
              if (_panelQueue) ...[
                const SizedBox(width: 24),
                Expanded(flex: 4, child: queue),
              ],
            ],
          )
        : Column(
            children: [
              Expanded(child: queue),
              const SizedBox(height: 8),
              controls,
            ],
          );

    final content = Column(
      children: [
        SizedBox(
          height: hinge.top,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24 + padding.left,
              padding.top + 8,
              24 + padding.right,
              8,
            ),
            child: Column(
              children: [
                const _Grabber(),
                const BreezeGuestChip(
                  onArtwork: true,
                  margin: EdgeInsets.only(bottom: 6),
                ), // Breeze 2.5
                Expanded(child: top),
              ],
            ),
          ),
        ),
        SizedBox(height: hinge.height),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              22 + padding.left,
              14,
              22 + padding.right,
              padding.bottom + 12,
            ),
            child: bottom,
          ),
        ),
      ],
    );

    return _sheet(context, metadata, content);
  }

  // ------------------------------------------------------------ panel

  Widget _buildPanel(
    BuildContext context,
    MediaItem metadata,
    BoxConstraints constraints,
  ) {
    // Breeze 2.4: room enough for the lyrics and the queue beside the
    // player: each gets its own card.
    final geometry = foldPlayerGeometry(
      constraints.biggest,
      padding: MediaQuery.paddingOf(context),
      textScale: MediaQuery.textScalerOf(context).scale(10) / 10,
    );
    if (geometry.split) return _buildFold(context, metadata, geometry);

    final w = constraints.maxWidth;
    final h = constraints.maxHeight;
    final landscape = w > h;
    final panelWidth = (w * (landscape ? 0.4 : 0.5)).clamp(340.0, 500.0);
    final panelHeight = landscape ? h : (h * 0.68).clamp(520.0, h);
    final padding = MediaQuery.paddingOf(context);

    final progress = OndeaPlayerRoute.progressOf(context);
    // Breeze 2.1: the edge facing the middle of the screen is rounded, like
    // a pane of glass laid over the app (Orikami).
    final radius = landscape
        ? const BorderRadius.horizontal(left: Radius.circular(34))
        : const BorderRadius.only(topLeft: Radius.circular(34));
    final panelRect = Rect.fromLTWH(
      w - panelWidth,
      h - panelHeight,
      panelWidth,
      panelHeight,
    );

    final panel = Padding(
      padding: EdgeInsets.fromLTRB(
        22,
        (landscape ? padding.top : 0) + 22,
        22 + padding.right,
        padding.bottom + 14,
      ),
      child: Column(
        children: [
          // Breeze 2.5: « Invité » while guest mode is on.
          const BreezeGuestChip(
            onArtwork: true,
            margin: EdgeInsets.only(bottom: 10),
          ),
          // Header and modes come with the queue; with the big artwork
          // the title goes under it, so the artwork shows once.
          AnimatedSize(
            duration: OngakuMotion.medium,
            curve: OngakuMotion.curve,
            alignment: Alignment.topCenter,
            child: _panelQueue
                ? Column(
                    children: [
                      _PanelHeader(metadata: metadata),
                      const SizedBox(height: 16),
                      const _ModeChips(),
                      const SizedBox(height: 10),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: OngakuMotion.medium,
              transitionBuilder: (child, a) =>
                  OndeaGlassReveal(animation: a, child: child),
              child: _panelQueue
                  ? const OndeaQueueView(
                      key: ValueKey('queue'),
                      dense: true,
                      showAutoplay: false,
                    )
                  : Column(
                      key: const ValueKey('art'),
                      children: [
                        Expanded(
                          child: Center(child: _BigArtwork(metadata: metadata)),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _TitleArtist(
                                metadata: metadata,
                                large: true,
                              ),
                            ),
                            const SizedBox(width: 8),
                            _StarButton(metadata: metadata),
                            const SizedBox(width: 8),
                            _MoreButton(metadata: metadata),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 10),
          const _ProgressBar(),
          const SizedBox(height: 4),
          const _TransportControls(size: 44),
          const OndeaOutputCaption(),
          const SizedBox(height: 12),
          _BottomButtons(
            metadata: metadata,
            lyricsOn: _panelLyrics,
            queueOn: _panelQueue,
            onLyrics: () => _toggleLyrics(true),
            onQueue: () => _toggleQueue(true),
          ),
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _white),
        child: Stack(
          children: [
            // The app dims behind the panel; tap it to close.
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: FadeTransition(
                  opacity: progress,
                  child: const ColoredBox(color: Color(0x8C000000)),
                ),
              ),
            ),
            // Lyrics slide out of the player into their own card beside
            // it, the same height; the page behind stays visible. The card
            // comes and goes with the panel.
            Positioned(
              right: panelWidth + 12,
              bottom: landscape ? padding.bottom + 12 : 0,
              height: landscape
                  ? panelHeight - padding.top - padding.bottom - 24
                  : panelHeight,
              width: (w - panelWidth - 12 - padding.left - 12).clamp(
                0.0,
                panelWidth * 1.15,
              ),
              child: AnimatedBuilder(
                animation: progress,
                builder: (context, child) => Opacity(
                  opacity: progress.value.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, 40 * (1 - progress.value)),
                    child: child,
                  ),
                ),
                child: IgnorePointer(
                  ignoring: !_panelLyrics,
                  child: AnimatedSlide(
                    offset: _panelLyrics ? Offset.zero : const Offset(0.6, 0),
                    duration: OngakuMotion.slow,
                    curve: OngakuMotion.settle,
                    child: AnimatedOpacity(
                      opacity: _panelLyrics ? 1 : 0,
                      duration: OngakuMotion.medium,
                      curve: OngakuMotion.curve,
                      child: AnimatedScale(
                        scale: _panelLyrics ? 1 : 0.9,
                        alignment: Alignment.centerRight,
                        duration: OngakuMotion.slow,
                        curve: OngakuMotion.settle,
                        child: ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(26),
                          child: ArtworkBackground(
                            translucent: true,
                            playing: _playing,
                            child: _lyricsBuilt
                                ? SyncedLyricsView(
                                    // Breeze 2.4: nothing ticks while the
                                    // card is kept built but hidden.
                                    active: _panelLyrics,
                                    fontSize: w - panelWidth > 600 ? 30 : 25,
                                    padding: const EdgeInsets.fromLTRB(
                                      28,
                                      20,
                                      24,
                                      0,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: OndeaPlayerMorph(
                metadata: metadata,
                target: panelRect,
                radius: radius,
                panel: true,
                backdropBlur: 28,
                background: ArtworkBackground(
                  dim: 0.35,
                  translucent: true,
                  blur: false,
                  playing: _playing,
                ),
                child: panel,
              ),
            ),
          ],
        ),
      ),
    );
  }
  // ------------------------------------------------------------ fold

  /// Breeze 2.4: the player panel, and the lyrics and queue in glass cards
  /// of their own on its left ([FoldArrangement]).
  Widget _buildFold(
    BuildContext context,
    MediaItem metadata,
    FoldPlayerGeometry geometry,
  ) {
    final padding = MediaQuery.paddingOf(context);
    final progress = OndeaPlayerRoute.progressOf(context);
    final room = geometry.companion;
    final initial = foldCardRects(
      geometry,
      lyrics: _fold.lyrics,
      queue: _fold.queue,
      split: _foldSplit.value,
      tab: _fold.tab,
    );

    final panel = Padding(
      padding: EdgeInsets.fromLTRB(
        22,
        padding.top + 22,
        22 + padding.right,
        padding.bottom + 14,
      ),
      child: Column(
        children: [
          // Breeze 2.5: « Invité » while guest mode is on.
          const BreezeGuestChip(
            onArtwork: true,
            margin: EdgeInsets.only(bottom: 10),
          ),
          Expanded(
            child: Center(child: _BigArtwork(metadata: metadata)),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _TitleArtist(metadata: metadata, large: true)),
              const SizedBox(width: 8),
              _StarButton(metadata: metadata),
              const SizedBox(width: 8),
              _MoreButton(metadata: metadata),
            ],
          ),
          const SizedBox(height: 10),
          const _ProgressBar(),
          const SizedBox(height: 4),
          const _TransportControls(size: 44),
          const OndeaOutputCaption(),
          const SizedBox(height: 12),
          _BottomButtons(
            metadata: metadata,
            lyricsOn: initial.showLyrics,
            queueOn: initial.showQueue,
            onLyrics: () =>
                _toggleFoldCard(FoldTab.lyrics, visible: initial.showLyrics),
            onQueue: () =>
                _toggleFoldCard(FoldTab.queue, visible: initial.showQueue),
          ),
        ],
      ),
    );

    // Built once per page build: moving the split only moves them.
    final lyricsCard = _FoldGlassCard(
      playing: _playing,
      child: _foldLyricsBuilt
          ? SyncedLyricsView(
              // Nothing ticks while the card is hidden.
              active: initial.showLyrics,
              fontSize: geometry.arrangement == FoldArrangement.columns
                  ? 28
                  : 25,
              padding: const EdgeInsets.fromLTRB(26, 20, 22, 0),
            )
          : const SizedBox.shrink(),
    );
    final queueCard = _FoldGlassCard(
      playing: _playing,
      child: const Padding(
        padding: EdgeInsets.fromLTRB(14, 16, 14, 0),
        child: Column(
          children: [
            _ModeChips(),
            SizedBox(height: 10),
            Expanded(child: OndeaQueueView(dense: true, showAutoplay: false)),
          ],
        ),
      ),
    );
    final tabs = _FoldTabs(
      tab: _fold.tab,
      onTab: (tab) => _setFold(_fold.copyWith(tab: tab)),
    );

    final cards = ValueListenableBuilder<double>(
      valueListenable: _foldSplit,
      builder: (context, split, _) {
        final rects = foldCardRects(
          geometry,
          lyrics: _fold.lyrics,
          queue: _fold.queue,
          split: split,
          tab: _fold.tab,
        );
        final duration = _foldDragging ? Duration.zero : OngakuMotion.slow;
        final divider = rects.divider;
        return Stack(
          children: [
            _FoldCardSlot(
              key: const ValueKey('fold-lyrics'),
              rect: rects.lyrics,
              visible: rects.showLyrics,
              duration: duration,
              child: lyricsCard,
            ),
            _FoldCardSlot(
              key: const ValueKey('fold-queue'),
              rect: rects.queue,
              visible: rects.showQueue,
              duration: duration,
              child: queueCard,
            ),
            _FoldCardSlot(
              key: const ValueKey('fold-tabs'),
              rect:
                  rects.tabs ??
                  Rect.fromLTWH(
                    room.left,
                    room.top,
                    room.width,
                    foldTabsHeight,
                  ),
              visible: rects.tabs != null,
              duration: duration,
              child: tabs,
            ),
            if (divider != null)
              Positioned.fromRect(
                rect: divider,
                child: _FoldDivider(
                  onDrag: (dy) {
                    _foldDragging = true;
                    _foldSplit.value = foldClampSplit(
                      _foldSplit.value + dy / (room.height - foldGap),
                    );
                  },
                  onEnd: () {
                    _foldDragging = false;
                    _fold = _fold.copyWith(split: _foldSplit.value);
                    unawaited(_fold.save());
                  },
                ),
              ),
          ],
        );
      },
    );

    return Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: _white),
        child: Stack(
          children: [
            // The app dims behind the player; tap it to close.
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: FadeTransition(
                  opacity: progress,
                  child: const ColoredBox(color: Color(0x8C000000)),
                ),
              ),
            ),
            // The cards come and go with the player.
            Positioned.fill(
              child: AnimatedBuilder(
                animation: progress,
                builder: (context, child) => Opacity(
                  opacity: progress.value.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, 40 * (1 - progress.value)),
                    child: child,
                  ),
                ),
                child: cards,
              ),
            ),
            Positioned.fill(
              child: OndeaPlayerMorph(
                metadata: metadata,
                target: geometry.panel,
                // The edge facing the middle of the screen is rounded.
                radius: const BorderRadius.horizontal(
                  left: Radius.circular(34),
                ),
                panel: true,
                backdropBlur: 28,
                background: ArtworkBackground(
                  dim: 0.35,
                  translucent: true,
                  blur: false,
                  playing: _playing,
                ),
                child: panel,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ================================================================ fold

/// Breeze 2.4: a glass card beside the wide player (lyrics, queue), like
/// the lyrics card of 2.1: the artwork's colours over the blurred app.
/// The blur shares the app's backdrop with the other cards (BackdropGroup).
class _FoldGlassCard extends StatelessWidget {
  const _FoldGlassCard({required this.child, this.playing});

  final Widget child;
  final Stream<bool>? playing;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(26),
        child: BackdropFilter.grouped(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: ArtworkBackground(
            translucent: true,
            blur: false,
            playing: playing,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Where a card of the wide player sits; it glides to a new place and
/// fades and shrinks a little when hidden (still built, so it comes back
/// at once). Its [child] is the same widget from build to build: moving
/// it does not rebuild it.
class _FoldCardSlot extends StatelessWidget {
  const _FoldCardSlot({
    super.key,
    required this.rect,
    required this.visible,
    required this.duration,
    required this.child,
  });

  final Rect rect;
  final bool visible;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = OngakuMotion.reduced(context);
    return AnimatedPositioned.fromRect(
      rect: rect,
      duration: reduced ? Duration.zero : duration,
      curve: OngakuMotion.settle,
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: OngakuMotion.of(context, OngakuMotion.medium),
            curve: OngakuMotion.curve,
            child: AnimatedScale(
              scale: visible || reduced ? 1 : 0.94,
              duration: OngakuMotion.slow,
              curve: OngakuMotion.settle,
              child: TickerMode(enabled: visible, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Paroles | File d'attente »: one card for both when the column is too
/// short for two.
class _FoldTabs extends StatelessWidget {
  const _FoldTabs({required this.tab, required this.onTab});

  final FoldTab tab;
  final ValueChanged<FoldTab> onTab;

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: _whiteA(0.14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Row(
            children: [
              for (final (value, label) in [
                (FoldTab.lyrics, strings.lyrics),
                (FoldTab.queue, strings.queue),
              ])
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: tab == value,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (tab == value) return;
                        HapticFeedback.selectionClick();
                        onTab(value);
                      },
                      child: AnimatedContainer(
                        duration: OngakuMotion.quick,
                        curve: OngakuMotion.curve,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: tab == value
                              ? _whiteA(0.78)
                              : Colors.transparent,
                        ),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: tab == value
                                ? Colors.black.withValues(alpha: 0.78)
                                : _white,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The handle between the lyrics and the queue: drag it to give one more
/// room than the other.
class _FoldDivider extends StatelessWidget {
  const _FoldDivider({required this.onDrag, required this.onEnd});

  final ValueChanged<double> onDrag;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: FoldStrings.of(context).resize,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
        onVerticalDragEnd: (_) => onEnd(),
        onVerticalDragCancel: onEnd,
        child: Center(
          child: Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: _whiteA(0.5),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    );
  }
}

// ================================================================ pieces

class _Grabber extends StatelessWidget {
  const _Grabber();

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 5,
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: _whiteA(0.45),
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

/// Big artwork that eases smaller while paused, like Apple Music.
class _BigArtwork extends StatelessWidget {
  const _BigArtwork({required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = c.biggest.shortestSide;
        final art = StreamBuilder<bool>(
          stream: audioHandler.playbackState.map((s) => s.playing).distinct(),
          initialData: audioHandler.playbackState.valueOrNull?.playing,
          builder: (context, snapshot) {
            final playing = snapshot.data ?? false;
            return AnimatedScale(
              scale: playing ? 1 : 0.82,
              duration: OngakuMotion.slow,
              curve: playing ? OngakuMotion.glass : OngakuMotion.curve,
              child: AnimatedSwitcher(
                duration: OngakuMotion.slow,
                child: DecoratedBox(
                  key: ValueKey(metadata.id),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: playing ? 0.4 : 0.2,
                        ),
                        blurRadius: 40,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  // Ondéa: the clip plays here once video mode is on.
                  child: OndeaClipFrame(
                    metadata: metadata,
                    size: size,
                    // Breeze 2.4: « Pochette animée », a silent loop of the
                    // clip over the still cover (visuel/).
                    artwork: OndeaAnimatedArtworkFrame(
                      metadata: metadata,
                      child: SongArtworkWidget(
                        metadata: metadata,
                        size: size,
                        borderRadius: 12,
                        errorWidgetIconSize: size * 0.3,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
        // Swipe sideways on the artwork to change song.
        return OngakuSwipeToSkip(
          onNext: audioHandler.skipToNext,
          onPrevious: audioHandler.skipToPrevious,
          // Breeze 2.2: double tap likes the song (gestes/).
          child: OndeaDoubleTapLike(
            enabled: ondeaDoubleTapLike,
            onDoubleTap: () => _likeByDoubleTap(metadata),
            // Tapping the artwork of a clip shows its video (Orikami).
            child: GestureDetector(
              onTap: () {
                // Breeze 2.2: the second tap of a double tap is a like.
                if (_swallowTap()) return;
                final clip = OndeaClipVideo.instance;
                if (clip.on.value || OndeaClipVideo.available(metadata)) {
                  HapticFeedback.selectionClick();
                  clip.toggle();
                  _clipTappedAt = DateTime.now();
                }
              },
              // Breeze 2.1: the mini player's artwork lands here.
              child: OndeaMorphTarget(
                part: OndeaMorphPart.art,
                radius: 12,
                child: art,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// When a tap on the artwork last showed or hid the clip.
DateTime? _clipTappedAt;

/// When the artwork was last double tapped: the tap that ends a double tap
/// reaches the artwork's own tap right after, and is dropped there.
DateTime? _doubleTappedAt;

bool _swallowTap() {
  final at = _doubleTappedAt;
  _doubleTappedAt = null;
  return at != null &&
      DateTime.now().difference(at) < const Duration(milliseconds: 200);
}

/// Breeze 2.2: a double tap on the artwork likes the song, or takes it out
/// of the favourites. The first tap of the two, which went to the clip at
/// once (no wait), is undone; the second is dropped ([_swallowTap]). Null
/// for a radio: nothing changes.
Future<bool?> _likeByDoubleTap(MediaItem metadata) async {
  final id = metadata.extras?['ytid']?.toString();
  if (id == null || id.isEmpty || metadata.extras?['isLive'] == true) {
    return null;
  }
  _doubleTappedAt = DateTime.now();
  final tapped = _clipTappedAt;
  if (tapped != null &&
      DateTime.now().difference(tapped) < const Duration(milliseconds: 600)) {
    _clipTappedAt = null;
    OndeaClipVideo.instance.toggle();
  }
  final liked = !isSongAlreadyLiked(id);
  unawaited(HapticFeedback.mediumImpact());
  await updateSongLikeStatus(id, liked, songData: mediaItemToMap(metadata));
  return liked;
}

class _PhoneArtworkView extends StatelessWidget {
  const _PhoneArtworkView({
    super.key,
    required this.metadata,
    required this.onLyrics,
  });

  final MediaItem metadata;

  /// The lyrics preview under the artwork opens the lyrics.
  final VoidCallback onLyrics;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(child: _BigArtwork(metadata: metadata)),
            ),
          ),
          Row(
            children: [
              Expanded(child: _TitleArtist(metadata: metadata, large: true)),
              const SizedBox(width: 8),
              _StarButton(metadata: metadata),
              const SizedBox(width: 8),
              _MoreButton(metadata: metadata),
            ],
          ),
          // A radio that films its studio: its live video.
          if (metadata.extras?['isLive'] == true)
            OndeaLiveVideoButton(station: metadata.title, onDark: true),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _TitleArtist extends StatelessWidget {
  const _TitleArtist({required this.metadata, this.large = false});

  final MediaItem metadata;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final links = ondeaCanOpenLinks(metadata);
    final titleStyle = TextStyle(
      color: _white,
      fontSize: large ? 21 : 17,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
    );
    final artistStyle = TextStyle(
      color: _whiteA(0.62),
      fontSize: large ? 19 : 16,
    );
    return AnimatedSwitcher(
      duration: OngakuMotion.medium,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previous, ?current],
      ),
      child: Column(
        key: ValueKey(metadata.id),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Ondéa: the title opens its album, the artist its page.
          _Link(
            enabled: links,
            label: LecteurStrings.of(context).goToAlbum,
            onTap: () => ondeaOpenAlbumWithBanner(context, metadata),
            child: OndeaMorphTarget(
              part: OndeaMorphPart.title,
              text: metadata.title,
              style: titleStyle,
              child: MarqueeWidget(
                manualScrollEnabled: false,
                animationDuration: const Duration(seconds: 8),
                backDuration: const Duration(seconds: 2),
                pauseDuration: const Duration(seconds: 2),
                child: Text(metadata.title, maxLines: 1, style: titleStyle),
              ),
            ),
          ),
          if ((metadata.artist ?? '').isNotEmpty)
            Builder(
              builder: (anchor) => _Link(
                enabled: links,
                label: LecteurStrings.of(context).goToArtist,
                onTap: () => ondeaOpenArtistOrChoose(anchor, metadata),
                child: OndeaMorphTarget(
                  part: OndeaMorphPart.artist,
                  text: metadata.artist,
                  style: artistStyle,
                  child: Text(
                    metadata.artist!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: artistStyle,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A title or name of the player that opens a page when tapped; it dims a
/// little under the finger.
class _Link extends StatefulWidget {
  const _Link({
    required this.enabled,
    required this.label,
    required this.onTap,
    required this.child,
  });

  final bool enabled;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Semantics(
      button: true,
      hint: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedOpacity(
          duration: OngakuMotion.quick,
          opacity: _down ? 0.55 : 1,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Small artwork, title and buttons above the lyrics or queue (phone).
class _CompactHeader extends StatelessWidget {
  const _CompactHeader({required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 10),
      child: _PanelHeader(metadata: metadata),
    );
  }
}

/// Artwork, title, artist, star and ⋮ (panel header).
class _PanelHeader extends StatelessWidget {
  const _PanelHeader({required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        OndeaMorphTarget(
          part: OndeaMorphPart.art,
          radius: 6,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: SongArtworkWidget(
              metadata: metadata,
              size: 64,
              borderRadius: 6,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(child: _TitleArtist(metadata: metadata)),
        const SizedBox(width: 8),
        _StarButton(metadata: metadata),
        const SizedBox(width: 8),
        _MoreButton(metadata: metadata),
      ],
    );
  }
}

/// ⋯: download, add to a playlist, share as an image, sound settings.
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) => _CircleButton(
    icon: Icons.more_horiz_rounded,
    tooltip: LecteurStrings.of(context).moreOptions,
    onPressed: () {
      HapticFeedback.selectionClick();
      showOndeaMoreMenu(context, metadata);
    },
  );
}

/// Favourite star: white disc when the song is liked.
class _StarButton extends StatelessWidget {
  const _StarButton({required this.metadata});

  final MediaItem metadata;

  @override
  Widget build(BuildContext context) {
    final id = metadata.extras?['ytid']?.toString();
    final isRadio = metadata.extras?['isLive'] == true;
    final Listenable source = isRadio
        ? userLikedRadioStations
        : userLikedSongsList;

    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        final liked =
            id != null &&
            (isRadio ? isRadioStationLiked(id) : isSongAlreadyLiked(id));
        return _CircleButton(
          tooltip: OngakuStrings.of(context).favorite,
          filled: liked,
          icon: liked ? Icons.star_rounded : Icons.star_outline_rounded,
          onPressed: id == null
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
                      songData: mediaItemToMap(metadata),
                    );
                  }
                },
        );
      },
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onPressed,
    this.filled = false,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final bool filled;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      // Breeze 3.0: reachable with a TV remote.
      child: BreezeTvFocusable(
        onTap: onPressed,
        child: GestureDetector(
          onTap: onPressed,
          child: AnimatedContainer(
            duration: OngakuMotion.quick,
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: filled ? _white : _whiteA(0.16),
            ),
            child: AnimatedSwitcher(
              duration: OngakuMotion.quick,
              transitionBuilder: (child, a) =>
                  ScaleTransition(scale: a, child: child),
              child: Icon(
                icon,
                key: ValueKey(icon),
                size: 22,
                color: filled ? Colors.black87 : _white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shuffle, repeat and Mode doux, above the queue (as in Apple Music).
class _ModeChips extends StatelessWidget {
  const _ModeChips();

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final isRadio =
        audioHandler.mediaItem.valueOrNull?.extras?['isLive'] == true;
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<bool>(
            valueListenable: shuffleNotifier,
            builder: (context, on, _) => _Chip(
              icon: Icons.shuffle_rounded,
              on: on,
              tooltip: strings.shuffle,
              onTap: isRadio
                  ? null
                  : () => audioHandler.setShuffleMode(
                      on
                          ? AudioServiceShuffleMode.none
                          : AudioServiceShuffleMode.all,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ValueListenableBuilder<AudioServiceRepeatMode>(
            valueListenable: repeatNotifier,
            builder: (context, mode, _) => _Chip(
              icon: mode == AudioServiceRepeatMode.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              on: mode != AudioServiceRepeatMode.none,
              tooltip: mode == AudioServiceRepeatMode.one
                  ? strings.repeatOne
                  : strings.repeat,
              onTap: isRadio ? null : () => _cycleRepeat(mode),
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Ondéa: "Lecture automatique", with the other modes.
        Expanded(child: _AutoplayChip(isRadio: isRadio)),
        const SizedBox(width: 12),
        Expanded(
          child: ValueListenableBuilder<CrossfadeMode>(
            valueListenable: crossfadeMode,
            builder: (context, mode, _) => _Chip(
              icon: Icons.waves_rounded,
              on: mode != CrossfadeMode.off,
              tooltip: OngakuStrings.of(context).crossfade,
              onTap: () => _showCrossfadeSheet(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// Similar songs take over when the queue ends; off in offline mode.
class _AutoplayChip extends StatelessWidget {
  const _AutoplayChip({required this.isRadio});

  final bool isRadio;

  @override
  Widget build(BuildContext context) {
    const source = MusifyQueueSource();
    final strings = LecteurStrings.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: source.offline,
      builder: (context, offline, _) => ValueListenableBuilder<bool>(
        valueListenable: source.autoplay,
        builder: (context, on, _) => _Chip(
          icon: Icons.all_inclusive_rounded,
          on: on && !offline,
          tooltip: strings.autoplay,
          onTap: offline || isRadio ? null : () => source.setAutoplay(!on),
        ),
      ),
    );
  }
}

/// Same cycle as Musify: off, all, one.
void _cycleRepeat(AudioServiceRepeatMode mode) {
  final queueLength = audioHandler.queue.valueOrNull?.length ?? 0;
  final next = switch (mode) {
    AudioServiceRepeatMode.none =>
      queueLength <= 1
          ? AudioServiceRepeatMode.one
          : AudioServiceRepeatMode.all,
    AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
    _ => AudioServiceRepeatMode.none,
  };
  repeatNotifier.value = next;
  audioHandler.setRepeatMode(next);
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.on,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final bool on;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final onTap = this.onTap;
    return Semantics(
      button: true,
      toggled: on,
      enabled: onTap != null,
      label: tooltip,
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          curve: OngakuMotion.curve,
          height: 40,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: on ? _whiteA(0.78) : _whiteA(0.14),
          ),
          child: Icon(
            icon,
            size: 22,
            color: on
                ? Colors.black.withValues(alpha: 0.75)
                : _whiteA(onTap == null ? 0.3 : 1),
          ),
        ),
      ),
    );
  }
}

/// Thick Apple style progress bar; grows while dragged.
class _ProgressBar extends StatefulWidget {
  const _ProgressBar();

  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  double? _dragValue;

  String _format(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PositionData>(
      stream: audioHandler.positionDataStream,
      initialData: audioHandler.currentPositionData,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final total = data?.duration ?? Duration.zero;
        // Radio stations have no end. A song whose length is not known yet
        // (the first moments of playback) is not "live": it just shows 0:00
        // until the duration arrives.
        final live =
            audioHandler.mediaItem.valueOrNull?.extras?['isLive'] == true;
        final seekable = !live && total > Duration.zero;
        final played = seekable
            ? (data!.position.inMilliseconds / total.inMilliseconds).clamp(
                0.0,
                1.0,
              )
            : 0.0;
        final value = _dragValue ?? played;
        final shown = seekable
            ? Duration(milliseconds: (total.inMilliseconds * value).round())
            : Duration.zero;

        return LayoutBuilder(
          builder: (context, c) {
            double toValue(double dx) => (dx / c.maxWidth).clamp(0.0, 1.0);
            void seekTo(double v) => audioHandler.seek(
              Duration(milliseconds: (total.inMilliseconds * v).round()),
            );

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: !seekable
                  ? null
                  : (d) => setState(
                      () => _dragValue = toValue(d.localPosition.dx),
                    ),
              onHorizontalDragUpdate: !seekable
                  ? null
                  : (d) => setState(
                      () => _dragValue = toValue(d.localPosition.dx),
                    ),
              onHorizontalDragEnd: !seekable
                  ? null
                  : (_) {
                      seekTo(_dragValue ?? value);
                      setState(() => _dragValue = null);
                    },
              onTapUp: !seekable
                  ? null
                  : (d) => seekTo(toValue(d.localPosition.dx)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  children: [
                    AnimatedContainer(
                      duration: OngakuMotion.quick,
                      height: _dragValue != null ? 11 : 7,
                      decoration: BoxDecoration(
                        color: _whiteA(0.22),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: value,
                        heightFactor: 1,
                        child: ColoredBox(
                          color: _dragValue != null ? _white : _whiteA(0.85),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DefaultTextStyle(
                      // Explicit family: a bare DefaultTextStyle would fall
                      // back to the system font for the times.
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: _whiteA(0.55),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      child: Row(
                        children: [
                          Text(live ? 'LIVE' : _format(shown)),
                          const Spacer(),
                          if (!live)
                            Text(
                              seekable ? '-${_format(total - shown)}' : '-:--',
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _TransportControls extends StatelessWidget {
  const _TransportControls({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    // Breeze 2.1: an episode gets −15 s / +30 s instead of previous / next.
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (isPodcastSongId(item?.extras?['ytid'] ?? item?.id)) {
          return _podcastControls(context);
        }
        return _musicControls(context);
      },
    );
  }

  Widget _podcastControls(BuildContext context) {
    final strings = PodcastStrings.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _PressIcon(
          icon: Icons.replay_rounded,
          glyph: PodcastSkipGlyph(seconds: 15, size: size, color: _white),
          size: size,
          tooltip: strings.back15,
          onTap: () => podcastSkip(const Duration(seconds: -15)),
        ),
        MiniPlayPauseButton(size: size * 1.3, color: _white),
        _PressIcon(
          icon: Icons.replay_rounded,
          glyph: PodcastSkipGlyph(
            seconds: 30,
            forward: true,
            size: size,
            color: _white,
          ),
          size: size,
          tooltip: strings.forward30,
          onTap: () => podcastSkip(const Duration(seconds: 30)),
        ),
      ],
    );
  }

  Widget _musicControls(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _PressIcon(
          icon: Icons.fast_rewind_rounded,
          size: size,
          tooltip: context.l10n?.skipToPrevious,
          onTap: audioHandler.skipToPrevious,
        ),
        MiniPlayPauseButton(size: size * 1.3, color: _white),
        _PressIcon(
          icon: Icons.fast_forward_rounded,
          size: size,
          tooltip: context.l10n?.skipToNext,
          onTap: audioHandler.skipToNext,
        ),
      ],
    );
  }
}

/// Icon that pops slightly under the finger, like the iOS transport keys.
class _PressIcon extends StatefulWidget {
  const _PressIcon({
    required this.icon,
    required this.size,
    required this.onTap,
    this.tooltip,
    this.glyph,
  });

  final IconData icon;

  /// Drawn instead of [icon] (Breeze 2.1: the podcast skip buttons).
  final Widget? glyph;
  final double size;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  State<_PressIcon> createState() => _PressIconState();
}

class _PressIconState extends State<_PressIcon> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.tooltip,
      // Breeze 3.0: reachable with a TV remote.
      child: BreezeTvFocusable(
        onTap: widget.onTap,
        child: GestureDetector(
          onTapDown: (_) => _set(true),
          onTapCancel: () => _set(false),
          onTapUp: (_) {
            _set(false);
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: AnimatedContainer(
            duration: OngakuMotion.fast,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _down ? _whiteA(0.14) : Colors.transparent,
            ),
            child: AnimatedScale(
              scale: _down ? 0.86 : 1,
              duration: OngakuMotion.fast,
              child:
                  widget.glyph ??
                  Icon(widget.icon, size: widget.size, color: _white),
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumeBar extends StatefulWidget {
  const _VolumeBar();

  @override
  State<_VolumeBar> createState() => _VolumeBarState();
}

/// The phone's media volume, as the volume keys set it. Not the player's
/// own volume, which the smooth transitions move up and down.
class _VolumeBarState extends State<_VolumeBar> {
  static final _android = !kIsWeb && Platform.isAndroid;

  // Breeze 3.0: a TV or speaker's volume while casting (lib/ongaku/cast/).
  late final Stream<double> _volume = breezeCastVolumes(
    _android ? OngakuSound.mediaVolume() : audioHandler.volumeStream,
  );

  /// While the finger is on the bar, and a moment after, the bar shows
  /// the finger's place, not the phone's volume steps (Ondéa: it jumped
  /// from step to step, which looked jerky).
  double? _held;
  Timer? _release;

  /// The last step asked of the phone, so a drag sends only real changes.
  double? _sent;

  void _set(double value) {
    _release?.cancel();
    setState(() => _held = value);
    if (_sent != null && (value - _sent!).abs() < 0.01) return;
    _sent = value;
    if (breezeCastSetVolume(value)) return; // Breeze 3.0
    _android
        ? OngakuSound.setMediaVolume(value)
        : audioHandler.setVolume(value);
  }

  void _end() {
    _sent = null;
    _release?.cancel();
    // The phone's volume has settled by then; the bar glides to it.
    _release = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _held = null);
    });
  }

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<double>(
      stream: _volume,
      initialData: _android ? null : audioHandler.volume,
      builder: (context, snapshot) {
        final held = _held;
        final target = (held ?? snapshot.data ?? 0).clamp(0.0, 1.0);
        return Row(
          children: [
            Icon(Icons.volume_mute_rounded, size: 20, color: _whiteA(0.55)),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  // The bar's track is 10 px in from each side.
                  double at(double dx) =>
                      ((dx - 10) / (c.maxWidth - 20)).clamp(0.0, 1.0);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (d) => _set(at(d.localPosition.dx)),
                    onHorizontalDragUpdate: (d) => _set(at(d.localPosition.dx)),
                    onHorizontalDragEnd: (_) => _end(),
                    onHorizontalDragCancel: _end,
                    onTapUp: (d) {
                      _set(at(d.localPosition.dx));
                      _end();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                      // Under the finger it follows at once; otherwise
                      // (volume keys, the end of a drag) it glides.
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: target),
                        duration: held != null
                            ? const Duration(milliseconds: 60)
                            : const Duration(milliseconds: 260),
                        curve: OngakuMotion.curve,
                        builder: (context, volume, _) => Container(
                          height: 7,
                          decoration: BoxDecoration(
                            color: _whiteA(0.22),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          clipBehavior: Clip.antiAlias,
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: volume,
                            heightFactor: 1,
                            child: ColoredBox(color: _whiteA(0.85)),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Icon(Icons.volume_up_rounded, size: 20, color: _whiteA(0.55)),
          ],
        );
      },
    );
  }
}

/// The row under the volume: lyrics, audio output, sleep timer, speed and
/// queue. Shuffle, repeat and Mode doux sit above the queue; download, add
/// to a playlist and share under ⋯.
class _BottomButtons extends StatelessWidget {
  const _BottomButtons({
    required this.metadata,
    required this.lyricsOn,
    required this.queueOn,
    required this.onLyrics,
    required this.onQueue,
  });

  final MediaItem metadata;
  final bool lyricsOn;
  final bool queueOn;
  final VoidCallback onLyrics;
  final VoidCallback onQueue;

  @override
  Widget build(BuildContext context) {
    final strings = LecteurStrings.of(context);
    final isRadio = metadata.extras?['isLive'] == true;
    return Row(
      children: [
        for (final button in [
          OndeaSquareButton(
            icon: Icons.format_quote_rounded,
            on: lyricsOn,
            tooltip: strings.lyrics,
            onTap: isRadio ? null : onLyrics,
          ),
          const OndeaOutputButton(),
          const BreezeEnsembleButton(), // Breeze 3.0: Écouter ensemble
          const OndeaSleepButton(),
          OndeaSpeedButton(enabled: !isRadio),
          OndeaSquareButton(
            icon: Icons.format_list_bulleted_rounded,
            on: queueOn,
            tooltip: strings.queue,
            onTap: isRadio ? null : onQueue,
          ),
        ])
          Expanded(child: Center(child: button)),
      ],
    );
  }
}

/// Enchaînement: off, Auto or a chosen length, in a panel out of its
/// button.
void _showCrossfadeSheet(BuildContext context) =>
    showOndeaCrossfadeSheet(context);
