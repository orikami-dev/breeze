/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/clip_strings.dart';
import 'package:musify/ongaku/storage/optimiser/data_mode.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/video/clip_video.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/ongaku/video/radio_live.dart';

/// "Vidéo en direct" for a station that films its studio on its own
/// YouTube channel; nothing when it does not (Orikami).
class OndeaLiveVideoButton extends StatefulWidget {
  const OndeaLiveVideoButton({
    super.key,
    required this.station,
    this.onDark = false,
  });

  final String station;

  /// Over the player's dark background.
  final bool onDark;

  @override
  State<OndeaLiveVideoButton> createState() => _OndeaLiveVideoButtonState();
}

class _OndeaLiveVideoButtonState extends State<OndeaLiveVideoButton> {
  late Future<String?> _live = _look();

  Future<String?> _look() =>
      // Breeze 2.2: not on mobile data with « Économiser les données ».
      ondeaClipVideos.value && ondeaDataMode.mayLoadClipVideos
      ? findStationLive(widget.station)
      : Future.value();

  @override
  void didUpdateWidget(OndeaLiveVideoButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.station != widget.station) _live = _look();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ClipStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<String?>(
      future: _live,
      builder: (context, snapshot) {
        final id = snapshot.data;
        final Widget child = id == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  onPressed: () => openLiveVideo(
                    context,
                    title: widget.station,
                    url: () => stationLiveUrl(id),
                  ),
                  icon: const Icon(Icons.live_tv_rounded, size: 20),
                  label: Text(strings.liveVideo),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: widget.onDark
                        ? Colors.white
                        : colorScheme.primary,
                    side: BorderSide(
                      color:
                          (widget.onDark ? Colors.white : colorScheme.primary)
                              .withValues(alpha: 0.5),
                    ),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
        return AnimatedSize(
          duration: OngakuMotion.medium,
          curve: OngakuMotion.curve,
          child: child,
        );
      },
    );
  }
}
