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

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// Two lines of the synced lyrics under the artwork: the line sung and the
/// next one, rising as the song goes. A tap opens the lyrics. Nothing shows
/// without time-synced lyrics (plain lyrics only have guessed times).
class OndeaLyricsPreview extends StatefulWidget {
  const OndeaLyricsPreview({
    super.key,
    required this.item,
    required this.onOpen,
    this.lyrics,
    this.positions,
  });

  final MediaItem item;
  final VoidCallback onOpen;

  /// Default: [fetchTimedLyrics] (shared with the lyrics view).
  final Future<TimedLyrics?>? lyrics;

  /// Default: the player's position.
  final Stream<Duration>? positions;

  @override
  State<OndeaLyricsPreview> createState() => _OndeaLyricsPreviewState();
}

class _OndeaLyricsPreviewState extends State<OndeaLyricsPreview> {
  /// The highlight lands with the voice, as in the lyrics view.
  static const _lead = Duration(milliseconds: 250);

  TimedLyrics? _lyrics;
  int _index = -1;
  StreamSubscription<Duration>? _position;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(OndeaLyricsPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _lyrics = null;
      _index = -1;
      _load();
    }
  }

  void _load() {
    unawaited(_position?.cancel());
    _position = null;
    final id = widget.item.id;
    final known = widget.lyrics == null ? timedLyricsInMemory(id) : null;
    if (known != null) {
      _use(known.lyrics);
      return;
    }
    (widget.lyrics ?? fetchTimedLyrics(widget.item))
        .then((lyrics) {
          if (mounted && widget.item.id == id) setState(() => _use(lyrics));
        })
        .catchError((Object _) {});
  }

  void _use(TimedLyrics? lyrics) {
    _lyrics = lyrics != null && lyrics.synced && lyrics.lines.isNotEmpty
        ? lyrics
        : null;
    if (_lyrics == null) return;
    final positions =
        widget.positions ??
        audioHandler.positionDataStream.map((data) => data.position);
    _position = positions.listen(_onPosition);
    if (widget.positions == null) {
      _index = _lyrics!.indexAt(
        audioHandler.currentPositionData.position + _lead,
      );
    }
  }

  void _onPosition(Duration position) {
    final lyrics = _lyrics;
    if (lyrics == null || !mounted) return;
    final index = lyrics.indexAt(position + _lead);
    if (index != _index) setState(() => _index = index);
  }

  @override
  void dispose() {
    unawaited(_position?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = _lyrics;
    return AnimatedSize(
      duration: OngakuMotion.medium,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: lyrics == null
          ? const SizedBox(width: double.infinity)
          : _lines(context, lyrics),
    );
  }

  Widget _lines(BuildContext context, TimedLyrics lyrics) {
    final lines = lyrics.lines;
    // Before the first line, the first two wait, dimmed.
    final singing = _index >= 0;
    final first = singing ? _index : 0;
    String text(int i) {
      if (i >= lines.length) return '';
      final t = lines[i].text.trim();
      return t.isEmpty ? '♪' : t;
    }

    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: LecteurStrings.of(context).openLyrics,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AnimatedSwitcher(
            duration: still ? Duration.zero : OngakuMotion.medium,
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.topLeft,
              children: [...previous, ?current],
            ),
            // The new line rises from below, the old one leaves upwards.
            transitionBuilder: (child, animation) {
              final incoming = child.key == ValueKey(first);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(0, incoming ? 0.35 : -0.35),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: SizedBox(
              key: ValueKey(first),
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      text(first),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(
                          alpha: singing ? 0.95 : 0.5,
                        ),
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        height: 1.3,
                      ),
                    ),
                  ),
                  ExcludeSemantics(
                    child: Text(
                      text(first + 1),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.42),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
