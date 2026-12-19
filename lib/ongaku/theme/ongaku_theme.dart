/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_motion.dart'
    show BreezePageTransitionsBuilder;
import 'package:musify/ongaku/visuel/artwork_accent.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart';

/// Ondéa's aurora pink, the default accent color (Apple Music's red up to
/// Ongaku 1.3). Same value as `ondeaAccentValue` in brand.dart.
const ongakuAccent = Color(0xFFFF2E7E);

/// Font bundled in assets/fonts/inter (SIL OFL), close to Apple's SF Pro.
const ongakuFontFamily = 'Inter';

/// Builds the app color scheme with upstream's logic (system colors, accent
/// setting), then swaps tinted Material surfaces for the theme's neutrals
/// (Ondéa's night and off-white, washi or sumi for the ORIKAMI palettes).
ColorScheme getOngakuColorScheme(
  ColorScheme? lightColorScheme,
  ColorScheme? darkColorScheme, {
  OndeaArtworkColors? artwork,
}) {
  // Upstream's seed logic (Musify 10.7 builds it in main.dart).
  final selected = brightness == Brightness.dark
      ? darkColorScheme
      : lightColorScheme;
  final scheme = ColorScheme.fromSeed(
    seedColor: useSystemColor.value && selected != null
        ? selected.primary
        : primaryColorSetting,
    brightness: brightness,
  );
  final isDark = scheme.brightness == Brightness.dark;
  final palette = ongakuPalette.value;
  // Ondéa: "Mode sombre OLED" (Musify's pure black setting) turns the
  // night's greys to black, in every theme.
  final grays = palette.neutrals(isDark, oled: usePureBlackColor.value);
  // Without system colors, use the accent exactly as picked instead of the
  // darker tone Material derives from it. The ORIKAMI palettes bring their
  // own accent.
  final own =
      palette.accent(isDark) ??
      (useSystemColor.value ? scheme.primary : primaryColorSetting);
  // Breeze 2.4 « Couleurs de la pochette »: the cover of the song playing
  // gives the accent (already readable on this theme's day or night);
  // null: the theme's own. [artwork]: the app's own unless a test gives one.
  final cover = (artwork ?? ondeaArtworkColors).accentFor(
    dark: isDark,
    neutrals: grays,
    own: ArtworkAccent(
      own,
      own.computeLuminance() > 0.5 ? Colors.black : Colors.white,
    ),
  );
  final accent = cover?.accent ?? own;
  final onAccent =
      cover?.onAccent ??
      (accent.computeLuminance() > 0.5 ? Colors.black : Colors.white);
  final accentSoft = artworkAccentSoft(accent, grays, isDark);

  // Breeze 2.3: the red of what removes or deletes is Apple's, on every
  // palette (Material's night red is a pale salmon).
  final danger = isDark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);

  return scheme.copyWith(
    error: danger,
    onError: Colors.white,
    errorContainer: Color.alphaBlend(
      danger.withValues(alpha: isDark ? 0.24 : 0.14),
      grays.grouped,
    ),
    onErrorContainer: danger,
    primary: accent,
    onPrimary: onAccent,
    primaryContainer: accentSoft,
    onPrimaryContainer: accent,
    // Upstream paints song titles with `secondary`; Apple uses the label color.
    secondary: grays.label,
    onSecondary: grays.background,
    secondaryContainer: grays.fill,
    onSecondaryContainer: accent,
    tertiary: accent,
    tertiaryContainer: accentSoft,
    onTertiaryContainer: accent,
    surface: grays.background,
    onSurface: grays.label,
    onSurfaceVariant: grays.secondaryLabel,
    surfaceDim: grays.background,
    surfaceBright: grays.elevated,
    surfaceContainerLowest: grays.background,
    surfaceContainerLow: grays.grouped,
    surfaceContainer: grays.grouped,
    surfaceContainerHigh: grays.fill,
    surfaceContainerHighest: grays.fillStrong,
    outline: grays.secondaryLabel,
    outlineVariant: grays.separator,
    surfaceTint: Colors.transparent,
    shadow: Colors.black,
  );
}

/// Upstream theme with Apple Music styling layered on top, so component
/// themes added upstream keep applying.
ThemeData getOngakuTheme(ColorScheme colorScheme) {
  final base = getAppTheme(colorScheme);
  final cs = colorScheme;
  final isDark = cs.brightness == Brightness.dark;

  final textTheme = base.textTheme.apply(
    fontFamily: ongakuFontFamily,
    bodyColor: cs.onSurface,
    displayColor: cs.onSurface,
  );

  const iosRadius = 12.0;

  return base.copyWith(
    textTheme: textTheme,
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: ongakuFontFamily),
    scaffoldBackgroundColor: cs.surface,
    canvasColor: cs.surface,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: cs.onSurface.withValues(alpha: 0.06),
    hoverColor: cs.onSurface.withValues(alpha: 0.04),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        // Breeze 3.1.1: the iOS slide, and on a TV its cheap transition.
        TargetPlatform.android: BreezePageTransitionsBuilder(),
        TargetPlatform.iOS: BreezePageTransitionsBuilder(),
        TargetPlatform.linux: BreezePageTransitionsBuilder(),
        TargetPlatform.macOS: BreezePageTransitionsBuilder(),
        TargetPlatform.windows: BreezePageTransitionsBuilder(),
      },
    ),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
      foregroundColor: cs.primary,
      centerTitle: false,
      titleSpacing: 20,
      toolbarHeight: 60,
      titleTextStyle: TextStyle(
        fontFamily: ongakuFontFamily,
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.9,
        color: cs.onSurface,
      ),
      iconTheme: IconThemeData(color: cs.primary, size: 24),
      actionsIconTheme: IconThemeData(color: cs.primary, size: 24),
    ),
    cardTheme: base.cardTheme.copyWith(
      color: cs.surfaceContainerLow,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(iosRadius),
      ),
    ),
    listTileTheme: base.listTileTheme.copyWith(
      textColor: cs.onSurface,
      iconColor: cs.primary,
    ),
    navigationBarTheme: base.navigationBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      height: 58,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      overlayColor: WidgetStateProperty.all(Colors.transparent),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 26,
          color: states.contains(WidgetState.selected)
              ? cs.primary
              : cs.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: ongakuFontFamily,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? cs.primary
              : cs.onSurfaceVariant,
        ),
      ),
    ),
    navigationRailTheme: base.navigationRailTheme.copyWith(
      backgroundColor: cs.surfaceContainerLow,
      indicatorColor: cs.surfaceContainerHigh,
      indicatorShape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      selectedIconTheme: IconThemeData(color: cs.primary, size: 24),
      unselectedIconTheme: IconThemeData(color: cs.primary, size: 24),
      selectedLabelTextStyle: TextStyle(
        fontFamily: ongakuFontFamily,
        color: cs.onSurface,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(
        fontFamily: ongakuFontFamily,
        color: cs.onSurface,
        fontSize: 15,
        fontWeight: FontWeight.w400,
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      year2023: true,
      trackHeight: 4,
      activeTrackColor: cs.primary,
      inactiveTrackColor: cs.surfaceContainerHighest,
      thumbColor: Colors.white,
      overlayShape: SliderComponentShape.noOverlay,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 8,
        elevation: 2,
        pressedElevation: 3,
      ),
      trackShape: const RoundedRectSliderTrackShape(),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: cs.surfaceContainerHigh,
        foregroundColor: cs.primary,
        disabledBackgroundColor: cs.surfaceContainerHigh,
        elevation: 0,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: ongakuFontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(iosRadius),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: cs.primary,
        side: BorderSide(color: cs.outlineVariant),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(iosRadius),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: cs.primary,
        textStyle: const TextStyle(
          fontFamily: ongakuFontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: cs.primary),
    ),
    floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
      backgroundColor: cs.primary,
      foregroundColor: cs.onPrimary,
      elevation: 2,
      shape: const CircleBorder(),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: cs.surfaceContainerHigh,
      selectedColor: cs.primary,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(
        fontFamily: ongakuFontFamily,
        color: cs.onSurface,
        fontWeight: FontWeight.w500,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: ongakuFontFamily,
        color: cs.onPrimary,
        fontWeight: FontWeight.w600,
      ),
      checkmarkColor: cs.onPrimary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.all(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xFF34C759) // iOS system green
            : cs.surfaceContainerHighest,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      thumbIcon: WidgetStateProperty.all(null),
    ),
    // Breeze 2.3: segmented controls like the filter chips (a soft track,
    // the chosen segment in the accent colour) instead of Material's
    // outlined ones.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: const Color(0xFF767680)
            .withValues(alpha: isDark ? 0.24 : 0.12),
        foregroundColor: cs.onSurface,
        selectedBackgroundColor: cs.primary,
        selectedForegroundColor: cs.onPrimary,
        side: BorderSide.none,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        textStyle: const TextStyle(
          fontFamily: ongakuFontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    // Breeze 2.3: one corner radius (12) for every text field.
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: const Color(0xFF767680)
          .withValues(alpha: isDark ? 0.24 : 0.12),
      hintStyle: TextStyle(color: cs.onSurfaceVariant),
      prefixIconColor: cs.onSurfaceVariant,
      suffixIconColor: cs.onSurfaceVariant,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: isDark ? const Color(0xFF2C2C2E) : cs.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(16)),
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: cs.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: cs.surfaceContainerHighest,
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: isDark ? const Color(0xFF2C2C2E) : cs.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dividerTheme: base.dividerTheme.copyWith(
      color: cs.outlineVariant,
      thickness: 0.5,
      space: 0.5,
    ),
    progressIndicatorTheme: base.progressIndicatorTheme.copyWith(
      color: cs.onSurfaceVariant,
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      backgroundColor: isDark
          ? const Color(0xFF2C2C2E)
          : const Color(0xFF1C1C1E),
      contentTextStyle: const TextStyle(
        fontFamily: ongakuFontFamily,
        color: Colors.white,
        fontWeight: FontWeight.w500,
      ),
      actionTextColor: cs.primary,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

/// iOS-like scrolling everywhere: rubber-band bounce and no glow.
class OngakuScrollBehavior extends MaterialScrollBehavior {
  const OngakuScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
