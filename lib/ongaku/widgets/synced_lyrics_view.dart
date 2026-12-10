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

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/karaoke_strings.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lyrics/karaoke_text.dart';
import 'package:musify/ongaku/lyrics/lyrics_card_sheet.dart';
import 'package:musify/ongaku/lyrics/lyrics_settings.dart';
import 'package:musify/ongaku/lyrics/lyrics_translation.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/lyrics/word_timing.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/widgets/spinner.dart';

/// Breeze 2.4: where the lyrics read the song from. The player in the
/// app ([PlayerLyricsClock]); tests give their own.
abstract class LyricsClock {
  /// The position heard now.
  Duration get position;
  bool get playing;

  /// The playback speed (1: normal).
  double get speed;

  /// Seeks, pauses and the player's regular position reports.
  Stream<void> get changes;

  void seek(Duration position);
}

/// The app's player as a [LyricsClock].
class PlayerLyricsClock implements LyricsClock {
  const PlayerLyricsClock();

  // just_audio moves the position on between its updates.
  @override
  Duration get position => audioHandler.audioPlayer.position;

  @override
  bool get playing => audioHandler.audioPlayer.playing;

  @override
  double get speed => audioHandler.audioPlayer.speed;

  @override
  Stream<void> get changes => audioHandler.positionDataStream;

  @override
  void seek(Duration position) => audioHandler.seek(position);
}

/// Apple Music style lyrics: the line being sung is bright and kept in view,
/// the others are dimmed. Tapping a line jumps to it.
///
/// Breeze 2.4: the line being sung lights up word by word (« Mot à mot »,
/// in the ⋯ of the view), and a long press on a line shares it as a card.
class SyncedLyricsView extends StatelessWidget {
  const SyncedLyricsView({
    super.key,
    this.fontSize = 30,
    this.padding = const EdgeInsets.fromLTRB(28, 24, 28, 24),
    this.active = true,
  });

  final double fontSize;
  final EdgeInsets padding;

  /// Breeze 2.4: false while the view is kept built but hidden (the open
  /// Fold's lyrics card): nothing ticks then.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      initialData: audioHandler.mediaItem.valueOrNull,
      builder: (context, snapshot) {
        final item = snapshot.data;
        if (item == null) return const SizedBox.shrink();
        return _LyricsLoader(
          key: ValueKey(item.id),
          item: item,
          fontSize: fontSize,
          padding: padding,
          active: active,
        );
      },
    );
  }
}

class _LyricsLoader extends StatefulWidget {
  const _LyricsLoader({
    super.key,
    required this.item,
    required this.fontSize,
    required this.padding,
    required this.active,
  });

  final MediaItem item;
  final double fontSize;
  final EdgeInsets padding;
  final bool active;

  @override
  State<_LyricsLoader> createState() => _LyricsLoaderState();
}

class _LyricsLoaderState extends State<_LyricsLoader> {
  late final Future<TimedLyrics?> _future = fetchTimedLyrics(widget.item);

  // Lyrics found earlier show at once, without a spinner in between.
  late final _known = timedLyricsInMemory(widget.item.id);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<TimedLyrics?>(
      future: _future,
      initialData: _known?.lyrics,
      builder: (context, snapshot) {
        final ready =
            _known != null || snapshot.connectionState == ConnectionState.done;
        final Widget child;
        if (!ready) {
          child = const Center(key: ValueKey('wait'), child: Spinner());
        } else if (snapshot.data == null || snapshot.data!.lines.isEmpty) {
          child = Center(
            key: const ValueKey('none'),
            child: Text(
              context.l10n?.lyricsNotAvailable ?? 'Lyrics not available',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ),
            ),
          );
        } else {
          child = OndeaLyricsLines(
            key: const ValueKey('lines'),
            songId: widget.item.id,
            item: widget.item,
            lyrics: snapshot.data!,
            fontSize: widget.fontSize,
            padding: widget.padding,
            active: widget.active,
          );
        }
        return AnimatedSwitcher(duration: OngakuMotion.medium, child: child);
      },
    );
  }
}

/// The lines of a song's lyrics, following [clock].
class OndeaLyricsLines extends StatefulWidget {
  const OndeaLyricsLines({
    super.key,
    required this.songId,
    required this.lyrics,
    required this.fontSize,
    required this.padding,
    this.item,
    this.active = true,
    this.clock = const PlayerLyricsClock(),
  });

  final String songId;

  /// The song, for the lyrics card (title, artist, artwork).
  final MediaItem? item;
  final TimedLyrics lyrics;
  final double fontSize;
  final EdgeInsets padding;
  final bool active;
  final LyricsClock clock;

  @override
  State<OndeaLyricsLines> createState() => OndeaLyricsLinesState();
}

class OndeaLyricsLinesState extends State<OndeaLyricsLines>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final List<GlobalKey> _keys = List.generate(
    widget.lyrics.lines.length,
    (_) => GlobalKey(),
  );
  StreamSubscription<void>? _position;
  // Ondéa: the player's position read every frame while playing. The
  // position stream only moves every quarter second, which made lines
  // light up late or unevenly.
  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastTick = Duration.zero;
  int _current = -1;

  // Breeze 2.4 « mot à mot »: the song's position in milliseconds, evened
  // out ([SmoothPlayhead]) and moved once a frame while the song plays.
  // Only the line being sung listens to it, and only to repaint itself:
  // no widget is rebuilt between two lines.
  final _playhead = ValueNotifier<int>(0);
  final _head = SmoothPlayhead();
  final _spans = <int, List<WordSpan>>{};

  /// The position the lines follow, for tests.
  @visibleForTesting
  int get playheadMs => _playhead.value;

  /// Whether the frame ticker runs, for tests.
  @visibleForTesting
  bool get ticking => _ticker.isActive;

  // Ondéa: the translation under each line (Orikami, 2026-12-08; it
  // replaced the timing pill).
  LyricsTranslation? _translation;
  bool _showTranslation = false;
  bool _translating = false;
  bool _alreadyYours = false;
  DateTime _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);

  LyricsClock get _clock => widget.clock;

  @override
  void initState() {
    super.initState();
    // Seeks and pauses arrive here; the ticker does the rest.
    _position = _clock.changes.listen((_) => _sync());
    lyricsWordByWord.addListener(_onSetting);
    _sync();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(_current);
    });
  }

  @override
  void didUpdateWidget(OndeaLyricsLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _onSetting() {
    if (mounted) setState(() {});
  }

  /// Takes the player's state as it is now: the ticker runs only while
  /// the song plays and the view shows.
  void _sync() {
    if (!mounted) return;
    final run = widget.active && _clock.playing;
    if (run && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
    if (!run && _ticker.isActive) _ticker.stop();
    if (!widget.active) return;
    _advance(0);
  }

  void _onTick(Duration elapsed) {
    final frame = (elapsed - _lastTick).inMicroseconds / 1000;
    _lastTick = elapsed;
    _advance(frame);
  }

  void _advance(double frameMs) {
    final ms = _head.advance(
      _clock.position.inMilliseconds,
      frameMs: frameMs,
      rate: _clock.speed,
      playing: _clock.playing,
    );
    _playhead.value = ms;
    _onPosition(Duration(milliseconds: ms));
  }

  void _onPosition(Duration position) {
    final index = lyricIndexAt(widget.lyrics, position);
    if (index == _current || !mounted) return;
    setState(() => _current = index);
    _follow(index);
  }

  List<WordSpan> _spansOf(int index) =>
      _spans[index] ??= lyricWordSpans(widget.lyrics, index);

  void _seekTo(int index) {
    // A seek asked here is taken at once, however short.
    _head.reset();
    _clock.seek(widget.lyrics.lines[index].time);
    _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);
  }

  void _share(int? index) {
    final item = widget.item ?? audioHandler.mediaItem.valueOrNull;
    if (item == null) return;
    HapticFeedback.mediumImpact();
    unawaited(
      showLyricsCardPicker(
        context,
        item: item,
        lyrics: widget.lyrics,
        initialLine: index ?? _current,
      ),
    );
  }

  void _openOptions(BuildContext anchor) {
    final strings = KaraokeStrings.of(context);
    unawaited(
      showOndeaGlassSheet<void>(
        context,
        anchor: anchor,
        width: 300,
        builder: (sheet) => ValueListenableBuilder<bool>(
          valueListenable: lyricsWordByWord,
          builder: (context, on, _) => OndeaMenuList(
            children: [
              if (widget.lyrics.synced)
                OndeaMenuRow(
                  key: const ValueKey('breeze-lyrics-word-by-word'),
                  icon: Icons.text_fields_rounded,
                  label: strings.wordByWord,
                  subtitle: strings.wordByWordHint,
                  selected: on,
                  onTap: () => setLyricsWordByWord(!on),
                ),
              OndeaMenuRow(
                key: const ValueKey('breeze-lyrics-share'),
                icon: Icons.ios_share_rounded,
                label: strings.shareLyrics,
                onTap: () {
                  Navigator.pop(sheet);
                  _share(null);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _follow(int index, {bool force = false}) {
    if (index < 0) {
      // Before the first line: the lyrics stay at the top.
      if (force && _scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 600),
          curve: OngakuMotion.curve,
        );
      }
      return;
    }
    final idle = DateTime.now().difference(_userScrolledAt);
    if (!force && idle < const Duration(seconds: 4)) return;
    final context = _keys[index].currentContext;
    if (context == null) return;
    Scrollable.ensureVisible(
      context,
      // The line being sung rides high, in the upper part of the view.
      alignment: 0.18,
      duration: const Duration(milliseconds: 700),
      curve: const Cubic(0.2, 0.9, 0.25, 1),
    );
  }

  String _target(BuildContext context) =>
      Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';

  Future<void> _toggleTranslation() async {
    if (_translating) return;
    if (_translation != null) {
      setState(() => _showTranslation = !_showTranslation);
      return;
    }
    final strings = OngakuStrings.of(context);
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final target = _target(context);
    setState(() => _translating = true);
    final result = await translateLyrics(widget.songId, [
      for (final line in widget.lyrics.lines) line.text,
    ], target);
    if (!mounted) return;
    setState(() {
      _translating = false;
      if (result != null && result.source == target) {
        _alreadyYours = true;
      } else if (result != null) {
        _translation = result;
        _showTranslation = true;
      }
    });
    if (overlay != null && (result == null || _alreadyYours)) {
      showOndeaBanner(
        overlay,
        result == null
            ? strings.lyricsTranslateFailed
            : strings.lyricsAlreadyYours,
        icon: Icons.translate_rounded,
      );
    }
    _follow(_current, force: true);
  }

  @override
  void dispose() {
    lyricsWordByWord.removeListener(_onSetting);
    _position?.cancel();
    _ticker.dispose();
    _playhead.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final strings = OngakuStrings.of(context);

    final target = _target(context);
    _translation ??= lyricsTranslationInMemory(widget.songId, target);
    final offer =
        !_alreadyYours &&
        (_translation != null ||
            (!offlineMode.value &&
                lyricsLookForeign([
                  for (final line in lyrics.lines) line.text,
                ], target)));

    return Stack(
      children: [
        Positioned.fill(child: _buildLines(context)),
        Positioned(
          right: 12,
          bottom: 8,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (offer) ...[
                _TranslatePill(
                  label: _showTranslation
                      ? strings.lyricsOriginal
                      : strings.lyricsTranslate,
                  active: _showTranslation,
                  busy: _translating,
                  onTap: _toggleTranslation,
                ),
                const SizedBox(width: 8),
              ],
              // Breeze 2.4: « Mot à mot » and « Partager des paroles ».
              Builder(
                builder: (pill) => _OptionsPill(
                  tooltip: KaraokeStrings.of(context).lyricsOptions,
                  onTap: () => _openOptions(pill),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLines(BuildContext context) {
    final lyrics = widget.lyrics;
    final strings = OngakuStrings.of(context);
    // Breeze 2.4: word by word, unless animations are reduced (then the
    // whole line lights up, as before) or the lyrics have no times.
    final wordByWord =
        lyrics.synced &&
        lyricsWordByWord.value &&
        !OngakuMotion.reduced(context);

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is UserScrollNotification) _userScrolledAt = DateTime.now();
        return false;
      },
      child: ShaderMask(
        // Lines fade out at the top and bottom edges, like Apple Music.
        shaderCallback: (rect) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, 0.04, 0.86, 1],
        ).createShader(rect),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: widget.padding.copyWith(
            // The lyrics start right under the song's header.
            top: widget.padding.top,
            // Room to bring the last line above the offset pill.
            bottom: widget.padding.bottom + 300,
          ),
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < lyrics.lines.length; i++)
                _LyricLineTile(
                  key: _keys[i],
                  text: lyrics.lines[i].text,
                  translation: _showTranslation
                      ? _translation?.lines.elementAtOrNull(i)
                      : null,
                  active: i == _current,
                  // Before the first line, the first one shows as next.
                  distance: _current < 0 ? i + 1 : (i - _current).abs(),
                  fontSize: widget.fontSize,
                  spans: wordByWord && i == _current ? _spansOf(i) : null,
                  playhead: _playhead,
                  onTap: lyrics.synced ? () => _seekTo(i) : null,
                  onLongPress: lyrics.lines[i].text.trim().isEmpty
                      ? null
                      : () => _share(i),
                ),
              if (!lyrics.synced)
                Padding(
                  padding: const EdgeInsets.only(top: 28),
                  child: Text(
                    strings.lyricsApproximate,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.5),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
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

class _LyricLineTile extends StatelessWidget {
  const _LyricLineTile({
    super.key,
    required this.text,
    required this.active,
    required this.distance,
    required this.fontSize,
    required this.playhead,
    this.spans,
    this.translation,
    this.onTap,
    this.onLongPress,
  });

  final String text;
  final String? translation;
  final bool active;
  final int distance;
  final double fontSize;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Breeze 2.4: the words of the line being sung and when each is sung;
  /// null for the other lines and when « Mot à mot » is off.
  final List<WordSpan>? spans;
  final ValueListenable<int> playhead;

  @override
  Widget build(BuildContext context) {
    final isPause = text.trim().isEmpty;
    final opacity = active ? 1.0 : (distance == 1 ? 0.42 : 0.3);
    final shown = isPause ? lyricPauseText : text;
    final spans = this.spans;
    final style = TextStyle(
      fontFamily: 'Inter',
      color: Colors.white.withValues(alpha: opacity),
      fontSize: fontSize,
      height: 1.18,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: fontSize * 0.32),
        child: AnimatedScale(
          scale: active ? 1 : 0.96,
          alignment: Alignment.centerLeft,
          duration: OngakuMotion.slow,
          curve: OngakuMotion.curve,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedDefaultTextStyle(
                duration: OngakuMotion.slow,
                curve: OngakuMotion.curve,
                style: style,
                // Breeze 2.4: the line being sung draws itself, word by
                // word; the same text at the same place as the `Text`.
                child: active && spans != null && spans.isNotEmpty
                    ? KaraokeText(
                        text: shown,
                        spans: spans,
                        playhead: playhead,
                        style: style.copyWith(color: Colors.white),
                        // What the next line shows at: no jump when a
                        // line starts.
                        dim: 0.42,
                      )
                    : Text(shown),
              ),
              // The translation, smaller, under the line (Apple Music).
              AnimatedSize(
                duration: OngakuMotion.medium,
                curve: OngakuMotion.curve,
                alignment: Alignment.topLeft,
                child: translation == null || translation!.isEmpty || isPause
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: EdgeInsets.only(top: fontSize * 0.18),
                        child: AnimatedDefaultTextStyle(
                          duration: OngakuMotion.slow,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            color: Colors.white.withValues(
                              alpha: opacity * (active ? 0.72 : 0.85),
                            ),
                            fontSize: fontSize * 0.6,
                            height: 1.22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                          child: Text(translation!),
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

/// Breeze 2.4: ⋯ over the lyrics (« Mot à mot », « Partager des paroles »).
class _OptionsPill extends StatelessWidget {
  const _OptionsPill({required this.tooltip, required this.onTap});

  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: GestureDetector(
          key: const ValueKey('breeze-lyrics-options'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            width: 34,
            height: 34,
            decoration: ShapeDecoration(
              shape: const CircleBorder(),
              color: Colors.white.withValues(alpha: 0.16),
            ),
            child: const Icon(
              Icons.more_horiz_rounded,
              size: 20,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// "Traduire" / "Original" over the lyrics, when they are in another
/// language than the app's (it took the place of the timing pill).
class _TranslatePill extends StatelessWidget {
  const _TranslatePill({
    required this.label,
    required this.active,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final bool active;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: OngakuMotion.medium,
          curve: OngakuMotion.curve,
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: active
                ? Colors.white.withValues(alpha: 0.92)
                : Colors.white.withValues(alpha: 0.16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                )
              else
                Icon(Icons.translate_rounded, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
