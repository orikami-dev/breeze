/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/dj/dj_mix.dart';
import 'package:musify/ongaku/l10n/dj_strings.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// Breeze 3.0 « Mix DJ » in the player's queue: a switch in its header and
/// a small badge between two songs that will be mixed on the beat.

Color _whiteA(double a) => Colors.white.withValues(alpha: a);

/// The mode to come back to when « Mix DJ » is switched off here.
CrossfadeMode _before = CrossfadeMode.auto;

/// Switches « Mix DJ » on (the mode of « Enchaînement ») or back to the
/// mode chosen before.
void toggleDjMix() {
  final mode = crossfadeMode.value;
  if (mode == CrossfadeMode.dj) {
    crossfadeMode.value = _before == CrossfadeMode.dj
        ? CrossfadeMode.auto
        : _before;
  } else {
    _before = mode;
    crossfadeMode.value = CrossfadeMode.dj;
  }
}

/// « Mix DJ » in the queue's header: a pill, filled when on.
class DjQueueToggle extends StatelessWidget {
  const DjQueueToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = DjStrings.of(context);
    return ValueListenableBuilder<CrossfadeMode>(
      valueListenable: crossfadeMode,
      builder: (context, mode, _) {
        final on = mode == CrossfadeMode.dj;
        return Semantics(
          button: true,
          toggled: on,
          label: strings.mixDj,
          excludeSemantics: true,
          child: Tooltip(
            message: on ? strings.toggleOn : strings.toggleOff,
            excludeFromSemantics: true,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                toggleDjMix();
              },
              borderRadius: BorderRadius.circular(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Center(
                  widthFactor: 1,
                  child: AnimatedContainer(
                    duration: OngakuMotion.quick,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: on ? _whiteA(0.88) : _whiteA(0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 16,
                          color: on
                              ? Colors.black.withValues(alpha: 0.78)
                              : _whiteA(0.85),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          strings.mixDj,
                          style: TextStyle(
                            color: on
                                ? Colors.black.withValues(alpha: 0.82)
                                : Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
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
      },
    );
  }
}

/// The small « Mix DJ » badge.
class DjMixBadge extends StatelessWidget {
  const DjMixBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = DjStrings.of(context);
    return Semantics(
      label: strings.badgeLabel,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: _whiteA(0.16),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.graphic_eq_rounded, size: 12, color: _whiteA(0.85)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                strings.mixDj,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _whiteA(0.9),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [child] (a queue row of [into]) with the badge above it when [out], the
/// song before, will be mixed on the beat into it.
class DjMixGap extends StatelessWidget {
  const DjMixGap({
    super.key,
    required this.out,
    required this.into,
    required this.child,
  });

  final Map? out;
  final Map into;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final out = this.out;
    if (out == null) return child;
    return ListenableBuilder(
      listenable: Listenable.merge([crossfadeMode, OndeaDjMix.matched]),
      builder: (context, child) {
        if (!OndeaDjMix.willMix(out, into)) return child!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: DjMixBadge(),
            ),
            child!,
          ],
        );
      },
      child: child,
    );
  }
}
