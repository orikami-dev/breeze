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
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/visuel/artwork_accent.dart';
import 'package:musify/ongaku/visuel/artwork_seed.dart';

/// Breeze 2.4 « Couleurs de la pochette » (Paramètres > Apparence): the
/// app's accent follows the cover of the song playing. Off by default.
final ondeaArtworkColorsOn = StoredSetting<bool>('breezeArtworkColors', false);

/// The seed colour the app's theme takes from the cover of the song
/// playing, or null: the chosen theme's own accent (option off, nothing
/// playing, a grey cover).
///
/// The theme is built from [seed] by `getOngakuColorScheme`; the app's root
/// listens and builds it again, once, and `MaterialApp` fades from the old
/// theme to the new one. So that this happens at most once per song:
/// * a cover gives one seed (the palette cache of `artwork_palette.dart`);
/// * a change waits [debounce] (skipping through songs changes nothing
///   until the last one stays), and for the finger to leave the screen
///   ([busy], at most [longestWait]): no theme change in a scroll or while
///   the player is dragged;
/// * a seed the eye cannot tell from the one in use changes nothing.
class OndeaArtworkColors extends ChangeNotifier {
  OndeaArtworkColors({
    required this.enabled,
    required this.source,
    this.debounce = const Duration(milliseconds: 700),
    this.retry = const Duration(milliseconds: 250),
    this.longestWait = const Duration(seconds: 5),
    this.busy,
  }) {
    enabled.addListener(_onEnabled);
    if (enabled.value) _attach(atOnce: true);
  }

  /// The option.
  final ValueListenable<bool> enabled;

  /// The palette of the song playing. Asked for only once the option is
  /// on (the app's one listens to the player).
  final ValueListenable<ArtworkPalette> Function() source;

  /// How long a new cover must stay before the theme takes its colour.
  final Duration debounce;

  /// How long to wait again while a finger is on the screen.
  final Duration retry;

  /// The longest a change waits for the finger to leave.
  final Duration longestWait;

  /// Whether a finger is on the screen (tests); null: watched here.
  final bool Function()? busy;

  ValueListenable<ArtworkPalette>? _source;
  Color? _seed;
  Color? _previous;
  Color? _pending;
  Timer? _timer;
  Duration _waited = Duration.zero;
  int _fingers = 0;

  /// The seed in use, or null: the theme's own accent.
  Color? get seed => _seed;

  /// The seed in use before the last change.
  Color? get previousSeed => _previous;

  /// Where the theme is between [previousSeed] (0) and [seed] (1). Moved,
  /// in a few steps, by `OndeaArtworkTheme` at the app's root; 1 at rest.
  double blend = 1;

  /// Whether a cover gives the accent now (or still does, fading out).
  bool get active => _seed != null || (blend < 1 && _previous != null);

  /// How many times the theme was asked to change (tests).
  int changes = 0;

  /// The accent of the cover on a theme's day or night, or null: the
  /// theme's [own]. Between two covers (see [blend]) a colour on the way
  /// from one accent to the other, with black or white on it, whichever
  /// reads best.
  ArtworkAccent? accentFor({
    required bool dark,
    required OngakuNeutrals neutrals,
    required ArtworkAccent own,
  }) {
    final to = _accentOf(_seed, dark, neutrals);
    if (blend >= 1) return to;
    final from = _accentOf(_previous, dark, neutrals);
    final accent = Color.lerp(
      (from ?? own).accent,
      (to ?? own).accent,
      blend.clamp(0, 1),
    )!;
    return ArtworkAccent(accent, readableOn(accent));
  }

  // The last accents worked out: a theme build asks for the same again.
  final _memo = <(Color, bool, OngakuNeutrals), ArtworkAccent>{};

  ArtworkAccent? _accentOf(Color? seed, bool dark, OngakuNeutrals neutrals) {
    if (seed == null) return null;
    final key = (seed, dark, neutrals);
    final known = _memo[key];
    if (known != null) return known;
    if (_memo.length >= 8) _memo.remove(_memo.keys.first);
    return _memo[key] = artworkAccent(seed, dark: dark, neutrals: neutrals);
  }

  void _onEnabled() {
    if (enabled.value) {
      _attach(atOnce: true);
    } else {
      _detach();
      _apply(null);
    }
  }

  void _attach({required bool atOnce}) {
    if (_source != null) return;
    final palette = _source = source()..addListener(_onPalette);
    if (busy == null) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    }
    // Turned on from the settings: the colour comes at once.
    if (atOnce) _apply(palette.value.seed);
  }

  void _detach() {
    _timer?.cancel();
    _timer = null;
    _source?.removeListener(_onPalette);
    if (_source != null && busy == null) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    }
    _source = null;
    _fingers = 0;
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _fingers++;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      if (_fingers > 0) _fingers--;
    }
  }

  void _onPalette() {
    _pending = _source?.value.seed;
    _waited = Duration.zero;
    _timer?.cancel();
    _timer = Timer(debounce, _settle);
  }

  void _settle() {
    _timer = null;
    final held = busy?.call() ?? _fingers > 0;
    if (held && _waited < longestWait) {
      _waited += retry;
      _timer = Timer(retry, _settle);
      return;
    }
    _apply(_pending);
  }

  void _apply(Color? seed) {
    if (sameArtworkSeed(seed, _seed)) return;
    _previous = _seed;
    _seed = seed;
    blend = 1;
    changes++;
    notifyListeners();
  }

  @override
  void dispose() {
    enabled.removeListener(_onEnabled);
    _detach();
    super.dispose();
  }
}

/// The app's one: the option of the settings and the cover of the song
/// playing.
final ondeaArtworkColors = OndeaArtworkColors(
  enabled: ondeaArtworkColorsOn,
  source: () => currentArtworkPalette,
);
