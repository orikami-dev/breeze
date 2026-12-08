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
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/main.dart';
import 'package:musify/models/position_data.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lyrics/lyrics_translation.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/widgets/spinner.dart';

/// Apple Music style lyrics: the line being sung is bright and kept in view,
/// the others are dimmed. Tapping a line jumps to it.
class SyncedLyricsView extends StatelessWidget {
  const SyncedLyricsView({
    super.key,
    this.fontSize = 30,
    this.padding = const EdgeInsets.fromLTRB(28, 24, 28, 24),
  });

  final double fontSize;
  final EdgeInsets padding;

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
  });

  final MediaItem item;
  final double fontSize;
  final EdgeInsets padding;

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
          child = _LyricsLines(
            key: const ValueKey('lines'),
            songId: widget.item.id,
            lyrics: snapshot.data!,
            fontSize: widget.fontSize,
            padding: widget.padding,
          );
        }
        return AnimatedSwitcher(duration: OngakuMotion.medium, child: child);
      },
    );
  }
}

class _LyricsLines extends StatefulWidget {
  const _LyricsLines({
    super.key,
    required this.songId,
    required this.lyrics,
    required this.fontSize,
    required this.padding,
  });

  final String songId;
  final TimedLyrics lyrics;
  final double fontSize;
  final EdgeInsets padding;

  @override
  State<_LyricsLines> createState() => _LyricsLinesState();
}

class _LyricsLinesState extends State<_LyricsLines>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final List<GlobalKey> _keys = List.generate(
    widget.lyrics.lines.length,
    (_) => GlobalKey(),
  );
  StreamSubscription<PositionData>? _position;
  // Ondéa: the player's position read every frame while playing. The
  // position stream only moves every quarter second, which made lines
  // light up late or unevenly.
  late final Ticker _ticker = createTicker((_) => _onPosition(_now()));
  int _current = -1;

  // Ondéa: the translation under each line (Orikami, 2026-12-08; it
  // replaced the timing pill).
  LyricsTranslation? _translation;
  bool _showTranslation = false;
  bool _translating = false;
  bool _alreadyYours = false;
  DateTime _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    // Seeks and pauses arrive here; the ticker does the rest.
    _position = audioHandler.positionDataStream.listen((data) {
      _onPosition(_now());
      final playing = audioHandler.audioPlayer.playing;
      if (playing && !_ticker.isActive) _ticker.start();
      if (!playing && _ticker.isActive) _ticker.stop();
    });
    if (audioHandler.audioPlayer.playing) _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPosition(_now()));
  }

  /// The position heard now: just_audio moves it on between its updates.
  Duration _now() => audioHandler.audioPlayer.position;

  void _onPosition(Duration position) {
    final index = lyricIndexAt(widget.lyrics, position);
    if (index == _current || !mounted) return;
    setState(() => _current = index);
    _follow(index);
  }

  void _follow(int index, {bool force = false}) {
    if (index < 0) {
      // Before the first line: the lyrics stay at the top.
      if (force && _scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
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
    _position?.cancel();
    _ticker.dispose();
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
        if (offer)
          Positioned(
            right: 12,
            bottom: 8,
            child: _TranslatePill(
              label: _showTranslation
                  ? strings.lyricsOriginal
                  : strings.lyricsTranslate,
              active: _showTranslation,
              busy: _translating,
              onTap: _toggleTranslation,
            ),
          ),
      ],
    );
  }

  Widget _buildLines(BuildContext context) {
    final lyrics = widget.lyrics;
    final strings = OngakuStrings.of(context);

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
                  onTap: lyrics.synced
                      ? () {
                          audioHandler.seek(lyrics.lines[i].time);
                          _userScrolledAt = DateTime.fromMillisecondsSinceEpoch(
                            0,
                          );
                        }
                      : null,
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
    this.translation,
    this.onTap,
  });

  final String text;
  final String? translation;
  final bool active;
  final int distance;
  final double fontSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isPause = text.isEmpty;
    final opacity = active ? 1.0 : (distance == 1 ? 0.42 : 0.3);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: fontSize * 0.32),
        child: AnimatedScale(
          scale: active ? 1 : 0.96,
          alignment: Alignment.centerLeft,
          duration: OngakuMotion.slow,
          curve: Curves.easeOutCubic,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedDefaultTextStyle(
                duration: OngakuMotion.slow,
                curve: Curves.easeOutCubic,
                style: TextStyle(
                  fontFamily: 'Inter',
                  color: Colors.white.withValues(alpha: opacity),
                  fontSize: fontSize,
                  height: 1.18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
                child: Text(isPause ? '• • •' : text),
              ),
              // The translation, smaller, under the line (Apple Music).
              AnimatedSize(
                duration: OngakuMotion.medium,
                curve: Curves.easeOutCubic,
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
          curve: Curves.easeOutCubic,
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
