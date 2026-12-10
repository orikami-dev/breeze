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
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/l10n/filtres_strings.dart';

/// Breeze 2.3: the small « E » next to an explicit song, as in Apple
/// Music. Shown whatever the explicit switch says.
class OndeaExplicitBadge extends StatelessWidget {
  const OndeaExplicitBadge({super.key, this.size = 14, this.color});

  final double size;

  /// The badge's colour (the text colour around it when null).
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone =
        color ??
        Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.75);
    return Semantics(
      label: FiltresStrings.of(context).explicit,
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tone,
          borderRadius: BorderRadius.circular(size * 0.22),
        ),
        child: Text(
          'E',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: size * 0.68,
            height: 1,
            fontWeight: FontWeight.w800,
            color: Theme.of(context).colorScheme.surface,
          ),
        ),
      ),
    );
  }
}

/// The badge and a small gap before the text after it, or nothing.
List<Widget> ondeaExplicitMark(Object? song, {double size = 13}) =>
    song is Map && song['explicit'] == true
    ? [OndeaExplicitBadge(size: size), SizedBox(width: size * 0.35)]
    : const [];

/// Explicit while « Masquer les titres explicites » is on: greyed in lists
/// and not played.
bool ondeaIsLocked(Object? song) => song is Map && OndeaFiltres.locked(song);
