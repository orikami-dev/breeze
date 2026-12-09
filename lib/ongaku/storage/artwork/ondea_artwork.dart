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
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/storage/artwork/artwork_urls.dart';
import 'package:musify/ongaku/storage/artwork/cover_store.dart';
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/artwork_provider.dart';

/// Pixels to decode a picture shown at [size] on this screen.
int ondeaCacheExtent(BuildContext context, double size) =>
    decodePixels(size, MediaQuery.maybeDevicePixelRatioOf(context) ?? 2);

/// [provider] decoded at the size shown rather than its full size: a 52 pt
/// tile no longer keeps a 1280 px picture in memory. Decoded by height:
/// covers are square or 16:9, and a square crop needs the full height.
ImageProvider ondeaSizedProvider(
  BuildContext context,
  ImageProvider provider,
  double size,
) {
  if (!size.isFinite || size <= 0) return provider;
  return ResizeImage.resizeIfNeeded(
    null,
    ondeaCacheExtent(context, size),
    provider,
  );
}

/// The real cover of a clip, known or looked up. Null while unknown.
String? _knownCover(Map song) {
  if (!ondeaClipCovers.value) return null;
  final artist = song['artist']?.toString() ?? '';
  final title = song['title']?.toString() ?? '';
  return ondeaCoverLookup.cached(artist, title)?.url;
}

bool get _mayLookUp =>
    ondeaClipCovers.value &&
    !offlineMode.value &&
    !ondeaDataMode.saving; // Breeze 2.2: one data mode check.

/// Looks up the cover of [song] when it is a clip without one yet; calls
/// [onFound] when a cover arrives.
void _lookUpCover(Map song, VoidCallback onFound) {
  if (!_mayLookUp || songVideoId(song) == null) return;
  final artist = song['artist']?.toString() ?? '';
  final title = song['title']?.toString() ?? '';
  if (ondeaCoverLookup.cached(artist, title) != null) return;
  unawaited(
    ondeaCoverLookup.find(artist, title).then((url) {
      if (url != null) onFound();
    }, onError: (_) {}),
  );
}

/// The artwork address a list row should load for [song], at [size]:
/// the real album cover of a clip when known (looked up in the background,
/// the row rebuilt when it arrives), YouTube Music art at the size shown,
/// and a 16:9 frame without black bands instead of the 120 px letterboxed
/// one for other clips.
String ondeaListArtworkUrl(
  BuildContext context,
  Map song,
  String url,
  double size,
) {
  if (url.isEmpty) return url;
  final px = ondeaCacheExtent(context, size);
  final videoId = youtubeVideoIdFromImage(url);
  if (videoId == null) return resizeGoogleArtwork(url, px);

  final cover = _knownCover(song);
  if (cover != null) return cover;
  if (context is Element) {
    final element = context;
    _lookUpCover(song, () {
      if (element.mounted) element.markNeedsBuild();
    });
  }
  // WebP so Musify's song bar does not mistake it for its tiny
  // "default.jpg" and stretch it.
  final lowData = ondeaDataMode.saving; // Breeze 2.2
  return px <= 192 || lowData
      ? 'https://i.ytimg.com/vi_webp/$videoId/mqdefault.webp'
      : YoutubeThumbnail.hq.urlFor(videoId);
}

/// The video id of a song that comes from YouTube (not a local file), from
/// its `ytid`: its thumbnails stand in when its artwork is missing or fails.
String? ondeaSongOwnVideoId(Map song) {
  if (song['isLocal'] == true) return null;
  final id = song['ytid']?.toString();
  return isYoutubeVideoId(id) ? id : null;
}

/// Musify's song artwork goes through [OndeaArtworkImage] (fallbacks,
/// square crop of clips). A switch so tests can keep Musify's widget.
bool ondeaUseSongArtwork = true;

/// The song fields [OndeaArtworkImage] reads, from a player item.
Map<String, Object?> ondeaArtworkSong(MediaItem item) {
  final extras = item.extras ?? const {};
  return {
    'ytid': extras['ytid'],
    'title': extras['ondeaRawTitle'] ?? item.title,
    'artist': extras['ondeaRawArtist'] ?? item.artist,
    'isLocal': extras['isLocal'] == true,
  };
}

/// The artwork address for the player and the notification: the real
/// cover of a clip when it is already known, else [fallback].
Uri ondeaArtUri(Map song, Uri fallback) {
  if (fallback.scheme == 'file') return fallback;
  if (!fallback.hasScheme) {
    // No address at all (some Explore songs): the clip's own thumbnail,
    // which YouTube makes for every video.
    final own = ondeaSongOwnVideoId(song);
    if (own != null) return Uri.parse(YoutubeThumbnail.hq.urlFor(own));
  }
  final cover = songVideoId(song) == null ? null : _knownCover(song);
  if (cover != null) return Uri.parse(cover);
  final videoId = songVideoId(song);
  if (videoId != null && ondeaClipCovers.value) {
    // Looked up now, used from the next song change on.
    _lookUpCover(song, () {});
  }
  return fallback;
}

/// Square artwork from any address Musify keeps (web, file, data, asset),
/// decoded at the size shown, with rounded corners.
///
/// YouTube clips: the best thumbnail first (maxres, then sd, then hq),
/// cropped to a centred square (the letterboxed ones zoomed past their
/// black bands), replaced by the real album cover when [song] is given and
/// one is found.
class OndeaArtworkImage extends StatefulWidget {
  const OndeaArtworkImage({
    super.key,
    required this.url,
    required this.size,
    this.song,
    this.borderRadius = 10,
    this.placeholder,
  });

  final String? url;
  final double size;
  final Map? song;
  final double borderRadius;
  final Widget? placeholder;

  @override
  State<OndeaArtworkImage> createState() => _OndeaArtworkImageState();
}

class _OndeaArtworkImageState extends State<OndeaArtworkImage> {
  /// Thumbnails that do not exist (no maxres for many videos), skipped
  /// at once next time.
  static final _missing = <String>{};

  int _attempt = 0;

  @override
  void didUpdateWidget(OndeaArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _attempt = 0;
  }

  @override
  void initState() {
    super.initState();
    final song = widget.song;
    if (song != null && youtubeVideoIdFromImage(widget.url) != null) {
      _lookUpCover(song, () {
        if (mounted) setState(() {});
      });
    }
  }

  Widget _placeholder(BuildContext context) =>
      widget.placeholder ??
      ColoredBox(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
        child: Center(
          child: Icon(
            Icons.music_note_rounded,
            size: widget.size * 0.36,
            color: Theme.of(context).colorScheme.onSurface
                .withValues(alpha: 0.3),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: _image(context),
      ),
    );
  }

  Widget _image(BuildContext context) {
    final url = widget.url?.trim() ?? '';
    final px = ondeaCacheExtent(context, widget.size);
    final song = widget.song;
    // The song's own clip, when the address is missing or fails.
    final ownVideo = song == null ? null : ondeaSongOwnVideoId(song);
    if (url.isEmpty || url == 'null') {
      return ownVideo != null
          ? _youtube(context, ownVideo, px)
          : _placeholder(context);
    }

    final videoId = youtubeVideoIdFromImage(url);
    if (videoId != null) {
      final cover = song == null ? null : _knownCover(song);
      // A cover that does not load falls back to the clip's thumbnails.
      if (cover != null) return _network(context, cover, px, videoId);
      return _youtube(context, videoId, px);
    }

    if (url.startsWith('http')) {
      return _network(context, resizeGoogleArtwork(url, px), px, ownVideo);
    }
    try {
      return Image(
        image: ResizeImage.resizeIfNeeded(null, px, ArtworkProvider.get(url)),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, _, _) => ownVideo != null
            ? _youtube(context, ownVideo, px)
            : _placeholder(context),
      );
    } catch (_) {
      return _placeholder(context);
    }
  }

  Widget _network(
    BuildContext context,
    String url,
    int px, [
    String? fallbackVideoId,
  ]) => CachedNetworkImage(
    imageUrl: url,
    fit: BoxFit.cover,
    memCacheHeight: px,
    fadeInDuration: OngakuMotion.quick,
    placeholder: (context, _) => _placeholder(context),
    errorWidget: (context, _, _) => fallbackVideoId != null
        ? _youtube(context, fallbackVideoId, px)
        : _placeholder(context),
  );

  Widget _youtube(BuildContext context, String videoId, int px) {
    final lowData = ondeaDataMode.saving; // Breeze 2.2
    final order = px <= 192 || lowData
        ? const [YoutubeThumbnail.mq, YoutubeThumbnail.hq]
        : youtubeThumbnailOrder();
    final candidates = [
      for (final thumb in order)
        if (!_missing.contains(thumb.urlFor(videoId))) thumb,
    ];
    if (_attempt >= candidates.length) return _placeholder(context);
    final thumb = candidates[_attempt];
    final url = thumb.urlFor(videoId);
    final scale = thumb.squareCropScale;
    return ClipRect(
      child: Transform.scale(
        scale: scale,
        child: CachedNetworkImage(
          key: ValueKey(url),
          imageUrl: url,
          fit: BoxFit.cover,
          width: widget.size,
          height: widget.size,
          // Decoded by height: the square shows the frame's full height.
          memCacheHeight: (px * scale).round(),
          fadeInDuration: OngakuMotion.quick,
          placeholder: (context, _) => _placeholder(context),
          errorWidget: (context, _, error) {
            // Only a thumbnail YouTube does not have (404) is skipped for
            // good; a network failure tries again next time.
            if ('$error'.contains('404')) {
              _missing.add(url);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) setState(() => _attempt = 0);
              });
            }
            return _placeholder(context);
          },
        ),
      ),
    );
  }
}

/// Cover of a playlist without its own picture: the first four different
/// song covers in a 2×2 mosaic, or, with fewer songs, a gradient with the
/// playlist's name. Playlists with a picture show it.
class OndeaPlaylistCover extends StatelessWidget {
  const OndeaPlaylistCover({
    super.key,
    required this.playlist,
    required this.size,
    this.borderRadius = 0,
  });

  final Map playlist;
  final double size;
  final double borderRadius;

  /// The covers of the first songs, without repeats (an album's songs share
  /// one cover).
  static List<String> mosaicUrls(Map playlist, {int count = 4}) {
    final songs = playlist['list'];
    if (songs is! List) return const [];
    final urls = <String>[];
    final seen = <String>{};
    for (final song in songs) {
      if (song is! Map) continue;
      final local = song['artworkPath']?.toString();
      final url = (local != null && local.isNotEmpty)
          ? local
          : songArtworkUrl(song);
      if (url == null) continue;
      final key = youtubeVideoIdFromImage(url) ?? url;
      if (!seen.add(key)) continue;
      urls.add(url);
      if (urls.length == count) break;
    }
    return urls;
  }

  @override
  Widget build(BuildContext context) {
    final image = playlist['image']?.toString();
    final Widget child;
    if (image != null && image.isNotEmpty && image != 'null') {
      child = OndeaArtworkImage(url: image, size: size, borderRadius: 0);
    } else {
      final urls = mosaicUrls(playlist);
      child = urls.length == 4
          ? _Mosaic(urls: urls, size: size)
          : OndeaGradientCover(
              title: playlist['title']?.toString() ?? '',
              size: size,
            );
    }
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: child,
      ),
    );
  }
}

class _Mosaic extends StatelessWidget {
  const _Mosaic({required this.urls, required this.size});

  final List<String> urls;
  final double size;

  @override
  Widget build(BuildContext context) {
    final half = size / 2;
    Widget tile(int i) =>
        OndeaArtworkImage(url: urls[i], size: half, borderRadius: 0);
    return Column(
      children: [
        Row(children: [tile(0), tile(1)]),
        Row(children: [tile(2), tile(3)]),
      ],
    );
  }
}

/// A gradient picked from the playlist's name, with the name on it.
class OndeaGradientCover extends StatelessWidget {
  const OndeaGradientCover({
    super.key,
    required this.title,
    required this.size,
  });

  final String title;
  final double size;

  /// Two colours from [title]: the same name always gets the same cover.
  static (Color, Color) colorsFor(String title) {
    var hash = 0;
    for (final unit in title.trim().toLowerCase().codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final hue = (hash % 360).toDouble();
    final top = HSLColor.fromAHSL(1, hue, 0.62, 0.58).toColor();
    final bottom = HSLColor.fromAHSL(1, (hue + 38) % 360, 0.7, 0.36).toColor();
    return (top, bottom);
  }

  @override
  Widget build(BuildContext context) {
    final (top, bottom) = colorsFor(title);
    final padding = size * 0.09;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Padding(
          padding: EdgeInsets.all(padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.music_note_rounded,
                color: Colors.white.withValues(alpha: 0.85),
                size: size * 0.16,
              ),
              const Spacer(),
              if (title.isNotEmpty && size >= 64)
                Flexible(
                  flex: 4,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.bottomLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: size - padding * 2),
                      child: Text(
                        cleanTrackTitle(title).title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                          fontSize: size * 0.12,
                          letterSpacing: -0.3,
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
