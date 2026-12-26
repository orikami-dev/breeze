/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/theme/app_themes.dart' show themeMode;

/// Page, card and text colours of a palette, for day or night.
class OngakuNeutrals {
  const OngakuNeutrals({
    required this.background,
    required this.grouped,
    required this.elevated,
    required this.fill,
    required this.fillStrong,
    required this.label,
    required this.secondaryLabel,
    required this.separator,
  });

  final Color background;
  final Color grouped;
  final Color elevated;
  final Color fill;
  final Color fillStrong;
  final Color label;
  final Color secondaryLabel;
  final Color separator;
}

/// Neutral grays, by day and by night (no tint). Its night was true black
/// until Orikami asked for it to match the others (2026-12-08): black is
/// now the "Mode sombre OLED" switch, for every theme.
const _sumiDay = OngakuNeutrals(
  background: Color(0xFFF4F4F5),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFE9E9EC),
  fillStrong: Color(0xFFDCDCE0),
  label: Color(0xFF111113),
  secondaryLabel: Color(0xFF66666C),
  separator: Color(0xFFD4D4D8),
);
const _sumiNight = OngakuNeutrals(
  background: Color(0xFF101012),
  grouped: Color(0xFF19191C),
  elevated: Color(0xFF19191C),
  fill: Color(0xFF242428),
  fillStrong: Color(0xFF333338),
  label: Color(0xFFF4F1EA),
  secondaryLabel: Color(0xFFA9A6A0),
  separator: Color(0xFF333338),
);

/// Breeze: every variant has its own white and its own night, faintly
/// tinted by its colour (Sumi keeps its plain greys), with white cards by
/// day like Sumi (Orikami, 2026-12-08). Pure black stays the "Mode sombre
/// OLED" switch.
const _washiDay = OngakuNeutrals(
  background: Color(0xFFF3ECEC),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFE9DFE0),
  fillStrong: Color(0xFFDCD1D3),
  label: Color(0xFF191314),
  secondaryLabel: Color(0xFF726265),
  separator: Color(0xFFD5C9CB),
);
const _washiNight = OngakuNeutrals(
  background: Color(0xFF181314),
  grouped: Color(0xFF231C1E),
  elevated: Color(0xFF231C1E),
  fill: Color(0xFF302729),
  fillStrong: Color(0xFF403639),
  label: Color(0xFFF4EEEF),
  secondaryLabel: Color(0xFFAF9EA2),
  separator: Color(0xFF403639),
);
const _aiOwnDay = OngakuNeutrals(
  background: Color(0xFFEBEDF1),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFDEE0E8),
  fillStrong: Color(0xFFD0D3DC),
  label: Color(0xFF121419),
  secondaryLabel: Color(0xFF606472),
  separator: Color(0xFFC8CBD4),
);
const _aiOwnNight = OngakuNeutrals(
  background: Color(0xFF141519),
  grouped: Color(0xFF1D1F25),
  elevated: Color(0xFF1D1F25),
  fill: Color(0xFF292B33),
  fillStrong: Color(0xFF383A43),
  label: Color(0xFFEFF1F5),
  secondaryLabel: Color(0xFFA2A5B3),
  separator: Color(0xFF383A43),
);
const _matchaOwnDay = OngakuNeutrals(
  background: Color(0xFFEDEFEC),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFE0E3E1),
  fillStrong: Color(0xFFD2D5D4),
  label: Color(0xFF131514),
  secondaryLabel: Color(0xFF646866),
  separator: Color(0xFFCBCECC),
);
const _matchaOwnNight = OngakuNeutrals(
  background: Color(0xFF141615),
  grouped: Color(0xFF1E2120),
  elevated: Color(0xFF1E2120),
  fill: Color(0xFF2A2D2C),
  fillStrong: Color(0xFF393C3B),
  label: Color(0xFFF0F2F0),
  secondaryLabel: Color(0xFFA4A9A6),
  separator: Color(0xFF393C3B),
);
const _sakuraOwnDay = OngakuNeutrals(
  background: Color(0xFFF2ECEF),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFE7DFE4),
  fillStrong: Color(0xFFDBD2D8),
  label: Color(0xFF181317),
  secondaryLabel: Color(0xFF70636C),
  separator: Color(0xFFD3CAD1),
);
const _sakuraOwnNight = OngakuNeutrals(
  background: Color(0xFF181417),
  grouped: Color(0xFF231E22),
  elevated: Color(0xFF231E22),
  fill: Color(0xFF2F2A2F),
  fillStrong: Color(0xFF3F393F),
  label: Color(0xFFF4F0F3),
  secondaryLabel: Color(0xFFAEA4AD),
  separator: Color(0xFF3F393F),
);
const _kinOwnDay = OngakuNeutrals(
  background: Color(0xFFF1EFEA),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFE5E2DE),
  fillStrong: Color(0xFFD8D5D0),
  label: Color(0xFF171512),
  secondaryLabel: Color(0xFF6D6861),
  separator: Color(0xFFD1CEC9),
);
const _kinOwnNight = OngakuNeutrals(
  background: Color(0xFF181613),
  grouped: Color(0xFF22201D),
  elevated: Color(0xFF22201D),
  fill: Color(0xFF2F2C28),
  fillStrong: Color(0xFF3F3C38),
  label: Color(0xFFF4F2EE),
  secondaryLabel: Color(0xFFADA8A1),
  separator: Color(0xFF3F3C38),
);

/// The night of any theme with the "Mode sombre OLED" switch on: the greys
/// of the pages and cards become black (OLED screens switch those pixels
/// off), the texts and the accent stay the theme's own.
OngakuNeutrals ondeaOledNight(OngakuNeutrals night) => OngakuNeutrals(
  background: const Color(0xFF000000),
  grouped: const Color(0xFF0C0C0D),
  elevated: const Color(0xFF0C0C0D),
  fill: const Color(0xFF19191B),
  fillStrong: const Color(0xFF242427),
  label: night.label,
  secondaryLabel: night.secondaryLabel,
  separator: const Color(0xFF1F1F22),
);

/// Ondéa: an airy, cool white by day and a deep, slightly blue night
/// (the night of the app icon), so the glass bars and panels floating over
/// the pages catch the colours under them. Replaced Ondéa's off-white
/// (#FAF9F6) and night (#0B0C13) of the first 2.0 builds.
const _glassDay = OngakuNeutrals(
  background: Color(0xFFF5F6FA),
  grouped: Color(0xFFFFFFFF),
  elevated: Color(0xFFFFFFFF),
  fill: Color(0xFFE8EAF0),
  fillStrong: Color(0xFFDADDE5),
  label: Color(0xFF0E0F14),
  secondaryLabel: Color(0xFF646776),
  separator: Color(0xFFD9DCE4),
);
const _glassNight = OngakuNeutrals(
  background: Color(0xFF08090D),
  grouped: Color(0xFF14161D),
  elevated: Color(0xFF14161D),
  fill: Color(0xFF1F222B),
  fillStrong: Color(0xFF2A2E39),
  label: Color(0xFFF5F6FA),
  secondaryLabel: Color(0xFF9A9DAB),
  separator: Color(0xFF262A35),
);

/// The app's themes: Ondéa, the default (clear glass bars and panels
/// over the pages, accent of your choice, aurora pink unless changed), and
/// its variants, the ORIKAMI palettes shared with Kamishibai: the same
/// glass, tinted by their own accent, on their own day and night, each
/// with its own app icon.
///
/// The value `ongaku` is kept for Ondéa: it is the name saved in the
/// settings and in backups, and the launcher alias, since Ongaku 1.3.
enum OngakuPalette {
  ongaku('Breeze', _glassDay, _glassNight, null, null),
  washi('Sunset', _washiDay, _washiNight, Color(0xFFE23B22), Color(0xFFFF5A40)),
  sumi('Dusk', _sumiDay, _sumiNight, Color(0xFF6A4BC4), Color(0xFFA993F5)),
  ai('Ocean', _aiOwnDay, _aiOwnNight, Color(0xFF2B57A6), Color(0xFF7A9DE8)),
  matcha(
    'Meadow',
    _matchaOwnDay,
    _matchaOwnNight,
    Color(0xFF4E7F2E),
    Color(0xFF8DC26A),
  ),
  sakura(
    'Blossom',
    _sakuraOwnDay,
    _sakuraOwnNight,
    Color(0xFFC8486F),
    Color(0xFFF28DAB),
  ),
  kin('Amber', _kinOwnDay, _kinOwnNight, Color(0xFFA87C00), Color(0xFFE8B931));

  const OngakuPalette(
    this.label,
    this.day,
    this.night,
    this.dayAccent,
    this.nightAccent,
  );

  final String label;
  final OngakuNeutrals day;
  final OngakuNeutrals night;

  /// Null for Ondéa: the accent picked in Couleur (or the system's).
  final Color? dayAccent;
  final Color? nightAccent;

  /// [oled]: the "Mode sombre OLED" switch (black instead of the night's
  /// greys).
  OngakuNeutrals neutrals(bool dark, {bool oled = false}) =>
      dark ? (oled ? ondeaOledNight(night) : night) : day;
  Color? accent(bool dark) => dark ? nightAccent : dayAccent;

  /// The default theme; the others are its variants.
  static const OngakuPalette base = ongaku;

  /// Ondéa's variants, in the picker's order.
  static List<OngakuPalette> get variants =>
      values.where((p) => p != base).toList();

  bool get isVariant => this != base;

  /// The theme saved under [name]. `glass` (the Liquid Glass theme of the
  /// first 2.0 builds, which became Ondéa) and any unknown value give
  /// Ondéa.
  static OngakuPalette fromName(Object? name) =>
      values.firstWhere((p) => p.name == name, orElse: () => base);

  /// Launcher icon of the theme (alias `PALETTE_ALIAS + name`, mipmaps).
  String get iconName => name;

  /// Launcher icon preview (made by scripts/make_ondea_icon.py).
  String get iconAsset => 'assets/icons/palettes/$iconName.webp';
}

/// The theme in use.
final ValueNotifier<OngakuPalette> ongakuPalette = ValueNotifier(
  _loadPalette(),
);

/// The saved theme. A value that is no longer a theme (`glass`, or one
/// from a newer version) is saved again as Ondéa, so the settings,
/// the next backup and the launcher icon agree.
OngakuPalette _loadPalette() {
  try {
    final settings = Hive.box('settings');
    final stored = settings.get('ongakuPalette');
    final palette = OngakuPalette.fromName(stored);
    if (stored != null && stored != palette.name) {
      settings.put('ongakuPalette', palette.name);
    }
    return palette;
  } catch (_) {
    return OngakuPalette.base;
  }
}

/// Reads the saved theme again (after a backup is restored).
void ongakuReloadPalette() => ongakuPalette.value = _loadPalette();

const _channel = MethodChannel('ongaku_sound');

/// Chooses a theme. The app icon follows when the app goes to the
/// background (changing it in the foreground could close the app).
void setOngakuPalette(OngakuPalette palette) {
  ongakuPalette.value = palette;
  try {
    Hive.box('settings').put('ongakuPalette', palette.name);
  } catch (_) {}
}

AppLifecycleListener? _iconListener;

/// The launcher alias of [palette]: with the theme mode on Système, the
/// one whose icon follows the phone's light or dark mode (white tile by
/// day, night tile by night; Orikami, 2026-12-08).
String ondeaLauncherAlias(OngakuPalette palette, ThemeMode mode) =>
    mode == ThemeMode.system ? '${palette.iconName}_auto' : palette.iconName;

/// Breeze 3.3: when the launcher entry last changed, until Android has
/// closed the task that was started from the old one.
DateTime? _iconSwitchedAt;

/// Whether the app's task was closed by the change of its launcher entry, and
/// not by the user: the music goes on (asked by the audio handler). Android
/// acts 1 s after the change, 10 s after before Android 11.
bool ondeaTaskClosedByIcon([DateTime? now]) {
  final at = _iconSwitchedAt;
  _iconSwitchedAt = null;
  return at != null &&
      (now ?? DateTime.now()).difference(at) < const Duration(seconds: 15);
}

/// Breeze 3.3: true while Breeze is behind a clip it opened in Cirrus
/// (lib/ongaku/tv/tv_cirrus.dart). Changing the launcher entry then would
/// close Breeze's task: Back from the clip would lead to the TV's home. The
/// entry follows the theme the next time the app is hidden.
bool ondeaBehindClip = false;

/// Keeps the launcher entry on the theme's (a phone's icon; a TV's card, one
/// per theme since Breeze 3.3, Orikami, 2026-12-26), and the opening screen
/// on the app's day or night mode (Android).
void ongakuWatchPaletteIcon() {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  Future<bool?> ask(String method, [Map<String, String>? arguments]) => _channel
      .invokeMethod<bool>(method, arguments)
      .catchError((Object _) => null);
  _iconListener ??= AppLifecycleListener(
    onHide: () async {
      // The next opening screen takes the app's day or night mode.
      unawaited(ask('setOpeningMode', {'mode': themeMode.name}));
      if (ondeaBehindClip) return;
      final at = _iconSwitchedAt = DateTime.now();
      final changed = await ask('setLauncherIcon', {
        'palette': ondeaLauncherAlias(ongakuPalette.value, themeMode),
      });
      if (changed != true && _iconSwitchedAt == at) _iconSwitchedAt = null;
    },
    // Back at once, before Android has closed the task of the old entry:
    // that entry stays until the next time the app is hidden.
    onShow: () async {
      ondeaBehindClip = false;
      if (_iconSwitchedAt == null) return;
      _iconSwitchedAt = null;
      await ask('keepLauncherIcon');
    },
  );
}
