/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/widgets/ongaku_ui_scale.dart';

/// Status and navigation bars that follow the app's theme, not the system's,
/// the app's soft fade-in when it opens, and its size fitted to the screen.
///
/// The Android window takes its background from the system day/night theme,
/// so a dark Ongaku on a phone in day mode showed a white navigation bar.
/// The bar is clear (the pages and the glass bars run under it) and its
/// icons take the app's contrast.
class OngakuSystemBars extends StatelessWidget {
  const OngakuSystemBars({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = colorScheme.brightness == Brightness.dark;
    final icons = dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        statusBarIconBrightness: icons,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: icons,
      ),
      // The app fades in over the plain opening screen, once.
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: OngakuMotion.quick,
        curve: OngakuMotion.curve,
        builder: (context, value, child) =>
            Opacity(opacity: value, child: child),
        // The glass bars share one read of what is behind them (one
        // backdrop per frame instead of one per bar).
        child: BackdropGroup(child: OngakuUiScale(child: child)),
      ),
    );
  }
}
