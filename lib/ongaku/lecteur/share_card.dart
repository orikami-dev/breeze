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
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/brand.dart' show appName;
import 'package:musify/ongaku/l10n/lecteur_strings.dart';
import 'package:musify/ongaku/lecteur/ondea_toast.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What the story image shows.
class ShareCardData {
  const ShareCardData({
    required this.title,
    required this.artist,
    required this.colors,
    required this.footer,
    this.artwork,
    this.logo,
  });

  final String title;
  final String artist;

  /// The artwork's palette, darkest first (`ArtworkPalette.colors`).
  final List<Color> colors;

  /// "En écoute sur Ondéa".
  final String footer;
  final ui.Image? artwork;
  final ui.Image? logo;
}

/// Story format, 9:16.
const shareCardSize = Size(1080, 1920);

/// Draws the story image: the artwork's colours in the background, the
/// artwork, the title and artist, and a discreet logo at the bottom. PNG.
Future<Uint8List> renderShareCard(ShareCardData data) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  paintShareCard(canvas, shareCardSize, data);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    shareCardSize.width.round(),
    shareCardSize.height.round(),
  );
  picture.dispose();
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('PNG encoding failed');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

@visibleForTesting
void paintShareCard(Canvas canvas, Size size, ShareCardData data) {
  final w = size.width, h = size.height;
  final colors = data.colors.length >= 4
      ? data.colors
      : ArtworkPalette.fallback.colors;
  paintShareCardBackdrop(canvas, size, colors);
  final art = paintShareCardArtwork(
    canvas,
    Rect.fromLTWH((w - w * 0.74) / 2, h * 0.16, w * 0.74, w * 0.74),
    data.artwork,
    colors,
  );
  _paintShareCardTexts(canvas, size, data, art);
  paintShareCardFooter(canvas, size, data.footer, data.logo);
}

/// The background of a share image: the artwork's colours ([colors], four
/// at least, darkest first), lighter at the top. Breeze 2.4: shared with
/// the lyrics card (`lib/ongaku/lyrics/lyrics_card.dart`).
void paintShareCardBackdrop(Canvas canvas, Size size, List<Color> colors) {
  final w = size.width, h = size.height;
  final rect = Offset.zero & size;

  // The artwork's colours, lighter at the top.
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, h),
        [
          Color.lerp(colors[1], Colors.white, 0.08)!,
          colors[0],
          Color.lerp(colors[0], Colors.black, 0.35)!,
        ],
        const [0, 0.55, 1],
      ),
  );
  for (final (color, x, y, r, a) in [
    (colors[1], 0.18, 0.12, 0.85, 0.75),
    (colors[2], 0.88, 0.50, 0.70, 0.60),
    (colors[3], 0.30, 0.92, 0.80, 0.50),
  ]) {
    final center = Offset(x * w, y * h);
    final radius = r * w;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          radius,
          [
            color.withValues(alpha: a),
            color.withValues(alpha: a * 0.4),
            color.withValues(alpha: 0),
          ],
          const [0, 0.45, 1],
        ),
    );
  }
  // Keeps white text readable at the bottom.
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(Offset(0, h * 0.5), Offset(0, h), [
        Colors.black.withValues(alpha: 0),
        Colors.black.withValues(alpha: 0.4),
      ]),
  );
}

/// The artwork in [art] (a square), rounded, with a soft shadow; a music
/// note on the artwork's colour when there is none. Returns [art].
Rect paintShareCardArtwork(
  Canvas canvas,
  Rect art,
  ui.Image? artwork,
  List<Color> colors,
) {
  final side = art.width;
  // 40 px on the story's large artwork.
  final scale = side / 800;
  final rounded = RRect.fromRectAndRadius(art, Radius.circular(40 * scale));
  canvas
    ..drawRRect(
      rounded.shift(Offset(0, 34 * scale)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 48 * scale),
    )
    ..save()
    ..clipRRect(rounded);
  if (artwork != null) {
    // Cover: the middle square of the picture.
    final iw = artwork.width.toDouble(), ih = artwork.height.toDouble();
    final s = math.min(iw, ih);
    canvas.drawImageRect(
      artwork,
      Rect.fromLTWH((iw - s) / 2, (ih - s) / 2, s, s),
      art,
      Paint()..filterQuality = FilterQuality.high,
    );
  } else {
    canvas.drawRect(art, Paint()..color = colors[2]);
    _paintText(
      canvas,
      String.fromCharCode(Icons.music_note_rounded.codePoint),
      TextStyle(
        fontFamily: Icons.music_note_rounded.fontFamily,
        package: Icons.music_note_rounded.fontPackage,
        fontSize: side * 0.4,
        color: Colors.white.withValues(alpha: 0.7),
      ),
      left: art.left,
      top: art.center.dy - side * 0.22,
      width: side,
    );
  }
  canvas.restore();
  return art;
}

void _paintShareCardTexts(
  Canvas canvas,
  Size size,
  ShareCardData data,
  Rect art,
) {
  final w = size.width;
  // Title and artist.
  final textWidth = w * 0.82;
  final left = (w - textWidth) / 2;
  var y = art.bottom + 96;
  y += _paintText(
    canvas,
    data.title,
    const TextStyle(
      fontFamily: 'Inter',
      fontSize: 66,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.2,
      height: 1.15,
      color: Colors.white,
    ),
    left: left,
    top: y,
    width: textWidth,
    maxLines: 2,
  );
  if (data.artist.isNotEmpty) {
    _paintText(
      canvas,
      data.artist,
      TextStyle(
        fontFamily: 'Inter',
        fontSize: 44,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: Colors.white.withValues(alpha: 0.74),
      ),
      left: left,
      top: y + 22,
      width: textWidth,
    );
  }
}

/// The small logo and [text] (« En écoute sur Breeze ») at the bottom.
void paintShareCardFooter(
  Canvas canvas,
  Size size,
  String text,
  ui.Image? logo, {
  double bottom = 150,
}) {
  final w = size.width, h = size.height;
  final footer = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: 32,
        fontWeight: FontWeight.w600,
        color: Colors.white.withValues(alpha: 0.78),
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: w * 0.7);
  const logoSide = 68.0;
  final total = (logo == null ? 0 : logoSide + 20) + footer.width;
  final x = (w - total) / 2;
  final baseline = h - bottom;
  if (logo != null) {
    final box = Rect.fromLTWH(x, baseline - logoSide / 2, logoSide, logoSide);
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(box, const Radius.circular(17)))
      ..drawImageRect(
        logo,
        Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
        box,
        Paint()..filterQuality = FilterQuality.high,
      )
      ..restore();
  }
  footer
    ..paint(
      canvas,
      Offset(
        x + (logo == null ? 0 : logoSide + 20),
        baseline - footer.height / 2,
      ),
    )
    ..dispose();
}

/// Paints [text] centred in [width]; returns its height.
double _paintText(
  Canvas canvas,
  String text,
  TextStyle style, {
  required double left,
  required double top,
  required double width,
  int maxLines = 1,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    maxLines: maxLines,
    ellipsis: '…',
  )..layout(minWidth: width, maxWidth: width);
  final height = painter.height;
  painter
    ..paint(canvas, Offset(left, top))
    ..dispose();
  return height;
}

/// Shares the song playing as a story image (Instagram, WhatsApp…): the
/// system share sheet with a 1080×1920 PNG.
Future<void> shareNowPlayingCard(BuildContext context) async {
  final metadata = audioHandler.mediaItem.valueOrNull;
  if (metadata == null) return;
  final overlay = Overlay.of(context, rootOverlay: true);
  final strings = LecteurStrings.of(context);
  final box = context.findRenderObject() as RenderBox?;
  final origin = box != null && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  // Only says so when it takes a moment (artwork to download).
  final slow = Timer(const Duration(milliseconds: 500), () {
    if (overlay.mounted) {
      showOndeaBanner(
        overlay,
        strings.shareCardMaking,
        icon: Icons.ios_share_rounded,
        duration: const Duration(seconds: 2),
      );
    }
  });
  try {
    final artwork = await loadShareCardArtwork(metadata);
    final logo = await loadShareCardLogo();
    final png = await renderShareCard(
      ShareCardData(
        title: metadata.title,
        artist: metadata.artist ?? '',
        colors: currentArtworkPalette.value.colors,
        footer: '${strings.shareListening} $appName',
        artwork: artwork,
        logo: logo,
      ),
    );
    artwork?.dispose();
    logo?.dispose();
    final directory = await getTemporaryDirectory();
    // One file, replaced each time: nothing piles up in the cache.
    final file = File('${directory.path}/breeze_share_card.png');
    await file.writeAsBytes(png, flush: true);
    slow.cancel();
    final artist = metadata.artist ?? '';
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        fileNameOverrides: ['$appName.png'],
        text: artist.isEmpty ? metadata.title : '${metadata.title} — $artist',
        sharePositionOrigin: origin,
      ),
    );
  } catch (e, stackTrace) {
    slow.cancel();
    logger.log(
      'Breeze player: share image failed',
      error: e,
      stackTrace: stackTrace,
    );
    if (overlay.mounted) {
      showOndeaBanner(
        overlay,
        strings.shareImageFailed,
        icon: Icons.error_outline_rounded,
      );
    }
  }
}

/// The artwork, from the downloaded file or over HTTPS (usually already in
/// the image cache); null when it cannot be read in time.
Future<ui.Image?> loadShareCardArtwork(MediaItem metadata) async {
  final uri = metadata.artUri;
  if (uri == null) return null;
  final ImageProvider provider;
  if (uri.scheme == 'file') {
    provider = FileImage(File(uri.toFilePath()));
  } else if (uri.scheme == 'https') {
    provider = CachedNetworkImageProvider(uri.toString());
  } else {
    return null;
  }
  try {
    return await _resolve(ResizeImage(provider, width: 1200));
  } catch (e) {
    // YouTube has no maxresdefault for every video: the hq one then.
    final text = uri.toString();
    if (text.contains('/maxresdefault.')) {
      try {
        return await _resolve(
          CachedNetworkImageProvider(
            text.replaceFirst('/maxresdefault.', '/hqdefault.'),
          ),
        );
      } catch (_) {}
    }
    logger.log('Breeze player: share image without artwork', error: e);
    return null;
  }
}

/// The app's icon, small, for the bottom of a share image.
Future<ui.Image?> loadShareCardLogo() async {
  try {
    final data = await rootBundle.load('assets/icons/ic_launcher.png');
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
      targetWidth: 136,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } catch (_) {
    return null;
  }
}

Future<ui.Image> _resolve(ImageProvider provider) {
  final completer = Completer<ui.Image>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      if (!completer.isCompleted) completer.complete(info.image.clone());
      info.dispose();
    },
    onError: (error, stackTrace) {
      stream.removeListener(listener);
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    },
  );
  stream.addListener(listener);
  return completer.future.timeout(
    const Duration(seconds: 8),
    onTimeout: () {
      stream.removeListener(listener);
      throw TimeoutException('artwork');
    },
  );
}
