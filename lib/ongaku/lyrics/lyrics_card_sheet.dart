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
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/brand.dart' show appName;
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';
import 'package:musify/ongaku/l10n/karaoke_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/lecteur/share_card.dart';
import 'package:musify/ongaku/lyrics/lyrics_card.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What the picker hands back: the lines chosen and the image's shape.
typedef LyricsCardChoice = ({List<String> lines, LyricsCardFormat format});

/// Breeze 2.4: « Partager des paroles ». Opens the glass sheet where 1 to
/// 5 lines in a row are picked ([initialLine], an index in [lyrics], is
/// picked already), then shares the card of [item].
Future<void> showLyricsCardPicker(
  BuildContext context, {
  required MediaItem item,
  required TimedLyrics lyrics,
  int initialLine = -1,
}) async {
  if (lyricsCardLines(lyrics).isEmpty) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final strings = KaraokeStrings.of(context);
  final box = context.findRenderObject();
  final origin = box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  final choice = await showOndeaGlassSheet<LyricsCardChoice>(
    context,
    tint: ondeaArtworkTint(item.artUri),
    width: 420,
    scrollable: false,
    builder: (sheet) => LyricsCardPicker(
      lyrics: lyrics,
      initialLine: initialLine,
      onShare: (choice) => Navigator.pop(sheet, choice),
    ),
  );
  if (choice == null || choice.lines.isEmpty) return;
  await shareLyricsCard(
    item: item,
    choice: choice,
    strings: strings,
    overlay: overlay,
    origin: origin,
  );
}

/// Draws the card and hands it to the system share sheet.
Future<void> shareLyricsCard({
  required MediaItem item,
  required LyricsCardChoice choice,
  required KaraokeStrings strings,
  OverlayState? overlay,
  Rect? origin,
}) async {
  // Only says so when it takes a moment (artwork to download).
  final slow = Timer(const Duration(milliseconds: 500), () {
    if (overlay != null && overlay.mounted) {
      showOndeaBanner(
        overlay,
        strings.cardMaking,
        icon: Icons.ios_share_rounded,
        duration: const Duration(seconds: 2),
      );
    }
  });
  try {
    final artwork = await loadShareCardArtwork(item);
    final logo = await loadShareCardLogo();
    final png = await renderLyricsCard(
      LyricsCardData(
        title: item.title,
        artist: item.artist ?? '',
        lines: choice.lines,
        colors: currentArtworkPalette.value.colors,
        footer: '${strings.listeningOn} $appName',
        format: choice.format,
        artwork: artwork,
        logo: logo,
      ),
    );
    artwork?.dispose();
    logo?.dispose();
    final directory = await getTemporaryDirectory();
    // One file, replaced each time: nothing piles up in the cache.
    final file = File('${directory.path}/breeze_lyrics_card.png');
    await file.writeAsBytes(png, flush: true);
    slow.cancel();
    final artist = item.artist ?? '';
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        fileNameOverrides: ['$appName.png'],
        text: artist.isEmpty ? item.title : '${item.title} — $artist',
        sharePositionOrigin: origin,
      ),
    );
  } catch (e, stackTrace) {
    slow.cancel();
    logger.log(
      'Breeze lyrics: card not shared',
      error: e,
      stackTrace: stackTrace,
    );
    if (overlay != null && overlay.mounted) {
      showOndeaBanner(
        overlay,
        strings.cardFailed,
        icon: Icons.error_outline_rounded,
      );
    }
  }
}

/// The content of the sheet: the lines of the song (a tap picks or lets
/// go, [tapLyricLine]), the shape of the image and « Partager ».
class LyricsCardPicker extends StatefulWidget {
  const LyricsCardPicker({
    super.key,
    required this.lyrics,
    required this.onShare,
    this.initialLine = -1,
  });

  final TimedLyrics lyrics;
  final int initialLine;
  final ValueChanged<LyricsCardChoice> onShare;

  @override
  State<LyricsCardPicker> createState() => _LyricsCardPickerState();
}

class _LyricsCardPickerState extends State<LyricsCardPicker> {
  late final _lines = lyricsCardLines(widget.lyrics);
  late LyricSelection? _selection = () {
    if (widget.initialLine < 0) return null;
    final row = lyricsCardRowOf(_lines, widget.initialLine);
    return row == null ? null : LyricSelection(row, row);
  }();
  LyricsCardFormat _format = LyricsCardFormat.square;
  static const _rowExtent = 46.0;
  late final _scroll = ScrollController(
    // The picked line a little under the top, the ones before in sight.
    initialScrollOffset: _selection == null
        ? 0
        : (_selection!.start * _rowExtent - 2 * _rowExtent).clamp(
            0,
            double.infinity,
          ),
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _tap(int row) {
    HapticFeedback.selectionClick();
    setState(() => _selection = tapLyricLine(_selection, row));
  }

  void _share() {
    final selection = _selection;
    if (selection == null) return;
    widget.onShare((
      lines: [
        for (var row = selection.start; row <= selection.end; row++)
          _lines[row].text,
      ],
      format: _format,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = KaraokeStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final selection = _selection;
    final count = selection?.count ?? 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OndeaSheetTitle(strings.shareLyrics),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
          child: Text(
            count == 0 ? strings.pickLines : strings.selected(count),
            key: const ValueKey('breeze-lyrics-card-count'),
            style: TextStyle(
              fontFamily: 'Inter',
              color: colorScheme.onSurface.withValues(alpha: 0.62),
              fontSize: 13,
              height: 1.3,
            ),
          ),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 330),
            child: ListView.builder(
              key: const ValueKey('breeze-lyrics-card-lines'),
              controller: _scroll,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const BouncingScrollPhysics(),
              itemCount: _lines.length,
              itemBuilder: (context, row) => _PickRow(
                key: ValueKey('breeze-lyrics-card-line-$row'),
                text: _lines[row].text,
                selected: selection?.contains(row) ?? false,
                first: selection?.start == row,
                last: selection?.end == row,
                onTap: () => _tap(row),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _FormatChip(
                key: const ValueKey('breeze-lyrics-card-square'),
                icon: Icons.crop_square_rounded,
                label: strings.formatSquare,
                selected: _format == LyricsCardFormat.square,
                onTap: () => setState(() => _format = LyricsCardFormat.square),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _FormatChip(
                key: const ValueKey('breeze-lyrics-card-story'),
                icon: Icons.crop_portrait_rounded,
                label: strings.formatStory,
                selected: _format == LyricsCardFormat.story,
                onTap: () => setState(() => _format = LyricsCardFormat.story),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('breeze-lyrics-card-share'),
          onPressed: count == 0 ? null : _share,
          icon: const Icon(Icons.ios_share_rounded, size: 19),
          label: Text(strings.share),
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            disabledBackgroundColor: ondeaGlassFill(context),
            disabledForegroundColor: colorScheme.onSurface.withValues(
              alpha: 0.38,
            ),
            minimumSize: const Size.fromHeight(48),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// The shape of the image, as a quiet choice: the chosen one takes the
/// tint of the picked lines, « Partager » stays the one strong button.
class _FormatChip extends StatelessWidget {
  const _FormatChip({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.8);
    final shape = BorderRadius.circular(14);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: shape,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: shape,
              color: selected
                  ? colorScheme.primary.withValues(alpha: 0.18)
                  : ondeaGlassFill(context),
              border: Border.all(
                color: selected
                    ? colorScheme.primary.withValues(alpha: 0.7)
                    : Colors.transparent,
                width: 1.2,
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 18, color: color),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: color,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line of the picker; the picked lines form one rounded block.
class _PickRow extends StatelessWidget {
  const _PickRow({
    super.key,
    required this.text,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final String text;
  final bool selected;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const radius = Radius.circular(12);
    final shape = BorderRadius.vertical(
      top: !selected || first ? radius : Radius.zero,
      bottom: !selected || last ? radius : Radius.zero,
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: shape,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: shape,
              color: selected
                  ? colorScheme.primary.withValues(alpha: 0.18)
                  : Colors.transparent,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: colorScheme.onSurface.withValues(
                            alpha: selected ? 1 : 0.78,
                          ),
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 10),
                      Icon(
                        Icons.check_rounded,
                        size: 19,
                        color: colorScheme.primary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
