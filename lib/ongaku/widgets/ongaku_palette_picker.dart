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
import 'package:musify/main.dart';
import 'package:musify/ongaku/l10n/ongaku_strings.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' show themeMode;

/// Settings > Apparence: the Thème row. A tap unfolds the themes below it as
/// cards, each showing its day and night colours, its glass bar and its app
/// icon, and the arrow turns; a second tap folds them. Ondéa Glass comes
/// first ("Par défaut"), then its variants. A card applies its theme at
/// once.
class OngakuPalettePicker extends StatefulWidget {
  const OngakuPalettePicker({super.key, this.borderRadius = BorderRadius.zero});

  final BorderRadius borderRadius;

  @override
  State<OngakuPalettePicker> createState() => _OngakuPalettePickerState();
}

class _OngakuPalettePickerState extends State<OngakuPalettePicker> {
  bool _open = false;

  /// Breeze 3.1.1: on a TV, OK on « Thème » unfolds the cards and puts the
  /// remote on the theme in use; Left and Right go from card to card, OK
  /// applies one (Orikami: « changer de thème c'est impossible »).
  final _cardNodes = <OngakuPalette, FocusNode>{};

  FocusNode _cardNode(OngakuPalette palette) => _cardNodes[palette] ??=
      FocusNode(debugLabel: 'Breeze theme ${palette.name}');

  @override
  void dispose() {
    for (final node in _cardNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _open = !_open);
    if (_open && BreezeTv.active.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open) _cardNode(ongakuPalette.value).requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = OngakuStrings.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<OngakuPalette>(
      valueListenable: ongakuPalette,
      builder: (context, current, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OngakuSettingsRow(
              title: strings.paletteTitle,
              icon: Icons.palette_rounded,
              borderRadius: _open ? BorderRadius.zero : widget.borderRadius,
              onTap: _toggle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    current.label,
                    style: TextStyle(
                      fontSize: 15,
                      color: colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: OngakuMotion.medium,
                    curve: OngakuMotion.curve,
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: colorScheme.onSurface.withValues(alpha: 0.3),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedSize(
              duration: OngakuMotion.medium,
              curve: OngakuMotion.curve,
              alignment: Alignment.topCenter,
              child: _open
                  ? ColoredBox(
                      color: colorScheme.surfaceContainerLow,
                      child: _cards(context, strings, colorScheme, current),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        );
      },
    );
  }

  Widget _cards(
    BuildContext context,
    OngakuStrings strings,
    ColorScheme colorScheme,
    OngakuPalette current,
  ) {
    void choose(OngakuPalette palette) {
      HapticFeedback.selectionClick();
      setOngakuPalette(palette);
      Musify.updateAppState(context, newThemeMode: themeMode);
    }

    final caption = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: colorScheme.onSurface.withValues(alpha: 0.55),
    );
    Widget group(String title, List<Widget> cards) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(title, style: caption),
        ),
        SizedBox(
          height: _cardHeight,
          child: Row(
            children: [
              for (final (i, card) in cards.indexed) ...[
                if (i > 0) const SizedBox(width: 10),
                card,
              ],
            ],
          ),
        ),
      ],
    );

    final variants = OngakuPalette.variants;
    final variantIndex = variants.indexOf(current);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // Opens on the theme in use.
            controller: ScrollController(
              initialScrollOffset: variantIndex > 0
                  ? _baseCardWidth + 25 + (variantIndex - 1) * (_cardWidth + 10)
                  : 0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                group(strings.paletteDefault, [
                  _PaletteCard(
                    palette: OngakuPalette.base,
                    width: _baseCardWidth,
                    selected: current == OngakuPalette.base,
                    focusNode: _cardNode(OngakuPalette.base),
                    onTap: () => choose(OngakuPalette.base),
                  ),
                ]),
                Container(
                  width: 1,
                  height: _cardHeight - 24,
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  color: colorScheme.outlineVariant,
                ),
                group(strings.paletteVariants, [
                  for (final palette in variants)
                    _PaletteCard(
                      // Breeze 3.1.1: the remote stays on its card when
                      // the theme it applies rebuilds the app.
                      key: ValueKey('breeze-theme-${palette.name}'),
                      palette: palette,
                      width: _cardWidth,
                      selected: palette == current,
                      focusNode: _cardNode(palette),
                      onTap: () => choose(palette),
                    ),
                ]),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Breeze 3.1.1: a TV shows a banner, not an icon: no hint there.
          if (!BreezeTv.active.value)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                strings.paletteHint,
                style: TextStyle(
                  fontSize: 12.5,
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Ondéa Glass's card is wider: the default, and its name is longer.
const double _baseCardWidth = 150;
const double _cardWidth = 116;
const double _cardHeight = 150;

class _PaletteCard extends StatelessWidget {
  const _PaletteCard({
    super.key,
    required this.palette,
    required this.width,
    required this.selected,
    required this.onTap,
    this.focusNode,
  });

  final OngakuPalette palette;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  /// The card's focus on a TV.
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final card = _card(context);
    // Breeze 3.1.1: a card is a remote stop on a TV (OK applies it; the
    // app's focus ring shows which one), a tap target elsewhere.
    if (!BreezeTv.active.value) return card;
    return FocusableActionDetector(
      focusNode: focusNode,
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap();
            return null;
          },
        ),
      },
      child: card,
    );
  }

  Widget _card(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final own = primaryColorSetting;
    final dayAccent = palette.dayAccent ?? own;
    final nightAccent = palette.nightAccent ?? own;
    return Semantics(
      button: true,
      selected: selected,
      label: palette.label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          width: width,
          padding: const EdgeInsets.all(3),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: selected ? colorScheme.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _Half(
                        neutrals: palette.day,
                        accent: dayAccent,
                        tint: palette.dayAccent,
                        dark: false,
                      ),
                      _Half(
                        neutrals: palette.night,
                        accent: nightAccent,
                        tint: palette.nightAccent,
                        dark: true,
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 50,
                  width: double.infinity,
                  color: palette.night.grouped,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: Row(
                    children: [
                      ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(7),
                        child: Image.asset(
                          palette.iconAsset,
                          width: 28,
                          height: 28,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          palette.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.night.label,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Day or night half of a card: page colour, the accent, two card lines
/// and the glass tab bar (tinted by a variant's accent) with its lens.
class _Half extends StatelessWidget {
  const _Half({
    required this.neutrals,
    required this.accent,
    required this.tint,
    required this.dark,
  });

  final OngakuNeutrals neutrals;
  final Color accent;

  /// The variant's accent, which tints its glass (none for Ondéa Glass).
  final Color? tint;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final base = dark ? neutrals.grouped : Colors.white;
    final glass = tint == null
        ? base
        : Color.alphaBlend(tint!.withValues(alpha: dark ? 0.1 : 0.06), base);
    return Expanded(
      child: ColoredBox(
        color: neutrals.background,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(7, 9, 7, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(height: 2),
              for (final w in [1.0, 0.7])
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: FractionallySizedBox(
                    widthFactor: w,
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: neutrals.fill,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                height: 14,
                padding: const EdgeInsets.all(2),
                decoration: ShapeDecoration(
                  color: glass.withValues(alpha: dark ? 0.8 : 0.9),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.22)
                          : Colors.black.withValues(alpha: 0.1),
                      width: 0.6,
                    ),
                  ),
                  shadows: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.4 : 0.1),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      decoration: ShapeDecoration(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.16)
                            : Colors.black.withValues(alpha: 0.06),
                        shape: const StadiumBorder(),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
