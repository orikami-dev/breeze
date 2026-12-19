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
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';

OverlayEntry? _current;

/// A small frosted banner at the top of the screen, above everything
/// (the full screen player too), gone after a few seconds. A new one
/// replaces the one showing. Used where there is no page to show a toast
/// on, such as a playback error.
void showOndeaBanner(
  OverlayState overlay,
  String text, {
  IconData icon = Icons.info_outline_rounded,
  Duration duration = const Duration(milliseconds: 3600),
  String? actionLabel,
  VoidCallback? onAction,
}) {
  _current?.remove();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _Banner(
      text: text,
      icon: icon,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
      onDone: () {
        if (_current == entry) _current = null;
        if (entry.mounted) entry.remove();
      },
    ),
  );
  _current = entry;
  overlay.insert(entry);
}

class _Banner extends StatefulWidget {
  const _Banner({
    required this.text,
    required this.icon,
    required this.duration,
    required this.onDone,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final IconData icon;
  final Duration duration;
  final VoidCallback onDone;

  /// Breeze 2.3: a word to tap at the end (« Annuler »).
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_Banner> createState() => _BannerState();
}

class _BannerState extends State<_Banner> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: OngakuMotion.medium,
    reverseDuration: OngakuMotion.quick,
  )..forward();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, _hide);
  }

  Future<void> _hide() async {
    _timer?.cancel();
    if (!mounted) return;
    await _controller.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 8;
    final curved = CurvedAnimation(
      parent: _controller,
      curve: OngakuMotion.curve,
      reverseCurve: OngakuMotion.curveIn,
    );
    return Positioned(
      top: top,
      left: 16,
      right: 16,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, -0.6),
                  end: Offset.zero,
                ).animate(curved),
                child: Semantics(
                  liveRegion: true,
                  child: GestureDetector(
                    onTap: _hide,
                    onVerticalDragEnd: (_) => _hide(),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: BackdropFilter(
                        // Breeze 3.1.1: no blur on a TV, an opaque toast.
                        enabled: BreezeTvMotion.blur,
                        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                        child: Material(
                          color: BreezeTvMotion.lite
                              ? const Color(0xFF202024)
                              : const Color(0xD9202024),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  widget.icon,
                                  size: 20,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    widget.text,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                                if (widget.actionLabel != null)
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      visualDensity: VisualDensity.compact,
                                      textStyle: const TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    onPressed: () {
                                      widget.onAction?.call();
                                      _hide();
                                    },
                                    child: Text(widget.actionLabel!),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
