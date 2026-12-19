/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';

/// How many times the app's theme is built while it goes from one cover's
/// colour to the next.
const artworkThemeSteps = 8;

/// How long that takes.
const artworkThemeFade = Duration(milliseconds: 480);

/// Applies a step at once (`MaterialApp` would otherwise start its own
/// fade, built again on every frame, for each of them).
const _atOnce = AnimationStyle(duration: Duration.zero);

/// Breeze 2.4 « Couleurs de la pochette », at the app's root: builds the
/// app again when the cover's colour changes, [artworkThemeSteps] times in
/// [artworkThemeFade] (one fade, in steps: what uses the theme is built
/// that many times, not once per frame), and never otherwise.
///
/// [builder] gets the `themeAnimationStyle` to give to `MaterialApp`: null
/// (its usual fade, for light or dark) except for a step of this fade.
class OndeaArtworkTheme extends StatefulWidget {
  const OndeaArtworkTheme({super.key, required this.builder, this.colors});

  final Widget Function(BuildContext context, AnimationStyle? themeAnimation)
  builder;

  /// The app's own unless a test gives one.
  final OndeaArtworkColors? colors;

  @override
  State<OndeaArtworkTheme> createState() => _OndeaArtworkThemeState();
}

class _OndeaArtworkThemeState extends State<OndeaArtworkTheme>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: artworkThemeFade,
  )..addListener(_onTick);

  late OndeaArtworkColors _colors;
  int _step = artworkThemeSteps;
  bool _stepBuild = false;

  @override
  void initState() {
    super.initState();
    _colors = (widget.colors ?? ondeaArtworkColors)..addListener(_onSeed);
  }

  @override
  void didUpdateWidget(OndeaArtworkTheme old) {
    super.didUpdateWidget(old);
    final colors = widget.colors ?? ondeaArtworkColors;
    if (identical(colors, _colors)) return;
    _colors.removeListener(_onSeed);
    _colors = colors..addListener(_onSeed);
  }

  /// The cover's colour changed: the fade starts (nothing to build yet).
  void _onSeed() {
    final still = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    // Breeze 3.1.1: on a TV too (one build instead of eight).
    if (still || BreezeTvMotion.lite) {
      // "Remove animations": the new colour at once.
      _fade.stop();
      _step = artworkThemeSteps;
      _colors.blend = 1;
      setState(() => _stepBuild = true);
      return;
    }
    _colors.blend = 0;
    _step = 0;
    _fade.forward(from: 0);
  }

  void _onTick() {
    final step = (_fade.value * artworkThemeSteps).ceil();
    if (step == _step) return;
    _step = step;
    _colors.blend = step / artworkThemeSteps;
    setState(() => _stepBuild = true);
  }

  @override
  void dispose() {
    _colors.removeListener(_onSeed);
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Only the build of a step applies at once: the next one, for another
    // reason (light or dark), fades as usual.
    final step = _stepBuild;
    _stepBuild = false;
    // Breeze 3.1.1: on a TV every change of theme is at once (MaterialApp
    // would build the whole app again on each frame of its fade).
    return widget.builder(
      context,
      step || BreezeTvMotion.lite ? _atOnce : null,
    );
  }
}
