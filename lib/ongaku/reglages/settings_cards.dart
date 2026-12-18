/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

// Breeze 2.3 (Orikami: « une page principale plus grande »): the Settings
// root as large category cards that fill the screen. A card has the
// category's tinted icon, its title, what is inside and one live value
// (the theme in use, the space used...).

/// Room between two cards.
const ondeaSettingsCardGap = 12.0;

/// A tall card (two columns) needs at least this width, or the cards go
/// one per line.
const _minTallWidth = 150.0;

/// Heights of a card: tall (grid) and wide (one per line, or the list of
/// the left pane).
const _tallMin = 174.0;
const _tallMax = 212.0;
const _wideMin = 86.0;

/// Wide cards whose summary holds on one line (wider than this) can be
/// lower.
const _wideRoomy = 320.0;
const _wideMinRoomy = 76.0;

/// Room between two cards of a list (a little less than in the grid).
const _listGap = 10.0;
const _wideMax = 118.0;

/// A wide card shows its value under the summary from this height.
const _wideValueFrom = 104.0;

/// Height of the text lines of a card at the normal text size (title, two
/// lines of summary, and the value): what grows with the system text size.
const _tallTextHeight = 74.0;
const _wideTextHeight = 80.0;
const _wideValueTextHeight = 104.0;

/// Tall cards are kept up to this much larger text (1.25 x).
const _tallTextGrow = 0.25;

/// How the cards are laid out in a given room (scrolling takes over below
/// the smallest card).
@immutable
class OndeaCardLayout {
  const OndeaCardLayout({
    required this.columns,
    required this.rowHeight,
    this.wideValue = true,
  });

  /// Two columns of tall cards when they fit, otherwise one wide card per
  /// line. [forceList]: always one per line (the left pane).
  factory OndeaCardLayout.of({
    required int count,
    required double width,
    required double height,
    bool forceList = false,
    double textScale = 1,
  }) {
    // Larger system text: the lines of a card get taller, so the cards do
    // too, and the two columns give way to one card per line (their
    // summaries would be cut).
    final grow = (textScale - 1).clamp(0.0, 2.0);
    final tall =
        !forceList &&
        grow <= _tallTextGrow &&
        (width - ondeaSettingsCardGap) / 2 >= _minTallWidth;
    final columns = tall ? 2 : 1;
    final rows = math.max(1, (count / columns).ceil());
    final gap = tall ? ondeaSettingsCardGap : _listGap;
    final share = (height - gap * (rows - 1)) / rows;
    final more = (tall ? _tallTextHeight : _wideTextHeight) * grow;
    final rowHeight = tall
        ? share.clamp(_tallMin + more, _tallMax + more)
        : share.clamp(
            (width >= _wideRoomy ? _wideMinRoomy : _wideMin) + more,
            _wideMax + more,
          );
    return OndeaCardLayout(
      columns: columns,
      rowHeight: rowHeight,
      wideValue: rowHeight >= _wideValueFrom + _wideValueTextHeight * grow,
    );
  }

  final int columns;
  final double rowHeight;

  /// A wide card has room for its value under the summary.
  final bool wideValue;

  bool get tall => columns > 1;

  double get gap => tall ? ondeaSettingsCardGap : _listGap;
}

/// One category of the Settings root.
@immutable
class OndeaCategoryCardData {
  const OndeaCategoryCardData({
    required this.id,
    required this.title,
    required this.icon,
    required this.tint,
    this.summary,
    this.value,
  });

  final String id;
  final String title;
  final IconData icon;
  final Color tint;
  final String? summary;
  final Widget? value;
}

/// The cards in rows of `layout.columns`, each `layout.rowHeight` high.
class OndeaCategoryGrid extends StatelessWidget {
  const OndeaCategoryGrid({
    super.key,
    required this.cards,
    required this.layout,
    required this.onTap,
    this.selectedId,
  });

  final List<OndeaCategoryCardData> cards;
  final OndeaCardLayout layout;
  final ValueChanged<String> onTap;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final columns = layout.columns;
    final rows = <Widget>[];
    for (var start = 0; start < cards.length; start += columns) {
      if (rows.isNotEmpty) rows.add(SizedBox(height: layout.gap));
      rows.add(
        SizedBox(
          height: layout.rowHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = start; i < start + columns; i++) ...[
                if (i > start) const SizedBox(width: ondeaSettingsCardGap),
                Expanded(
                  child: i < cards.length
                      ? OndeaCategoryCard(
                          key: ValueKey(
                            'ondea-settings-category-${cards[i].id}',
                          ),
                          data: cards[i],
                          tall: layout.tall,
                          showValue: layout.tall || layout.wideValue,
                          selected: cards[i].id == selectedId,
                          onTap: () => onTap(cards[i].id),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// A large glass card: tinted icon, title, summary, live value.
class OndeaCategoryCard extends StatelessWidget {
  const OndeaCategoryCard({
    super.key,
    required this.data,
    required this.tall,
    required this.onTap,
    this.showValue = true,
    this.selected = false,
  });

  final OndeaCategoryCardData data;

  /// Icon above the text (grid); otherwise icon on the left (list).
  final bool tall;
  final bool showValue;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final tint = data.tint;
    final base = colorScheme.surfaceContainerLow;
    // A wash of the category's colour from the icon's corner, stronger on
    // the chosen card: the glass of the Home and Library tiles.
    final wash = Color.alphaBlend(
      tint.withValues(alpha: selected ? 0.30 : (dark ? 0.16 : 0.10)),
      base,
    );
    final radius = BorderRadius.circular(tall ? 22 : 18);
    final muted = colorScheme.onSurface.withValues(alpha: 0.58);
    final valueColor = Color.lerp(
      tint,
      colorScheme.onSurface,
      dark ? 0.25 : 0.35,
    )!;

    final icon = Container(
      width: tall ? 46 : 42,
      height: tall ? 46 : 42,
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(tint, Colors.white, 0.18)!,
            Color.lerp(tint, Colors.black, 0.12)!,
          ],
        ),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(tall ? 13 : 12),
        ),
        shadows: [
          BoxShadow(
            color: tint.withValues(alpha: dark ? 0.35 : 0.28),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(data.icon, size: tall ? 26 : 23, color: Colors.white),
    );
    final chevron = Icon(
      Icons.chevron_right_rounded,
      size: 22,
      color: colorScheme.onSurface.withValues(alpha: 0.3),
    );
    final title = Text(
      data.title,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        fontSize: tall ? 18 : 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: colorScheme.onSurface,
      ),
    );
    final summary = data.summary == null
        ? null
        : Text(
            data.summary!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, height: 1.28, color: muted),
          );
    final value = !showValue || data.value == null
        ? null
        : DefaultTextStyle.merge(
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: data.value!,
          );

    final Widget content;
    if (tall) {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [icon, const Spacer(), chevron],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: title,
              ),
            ),
            if (summary != null) ...[
              const SizedBox(height: 3),
              Padding(padding: const EdgeInsets.only(right: 6), child: summary),
            ],
            // The values of a row line up at the bottom.
            const Spacer(),
            ?value,
          ],
        ),
      );
    } else {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: title,
                  ),
                  if (summary != null) ...[const SizedBox(height: 2), summary],
                  if (value != null) ...[const SizedBox(height: 4), value],
                ],
              ),
            ),
            chevron,
          ],
        ),
      );
    }

    return Semantics(
      button: true,
      selected: selected,
      child: AnimatedContainer(
        duration: OngakuMotion.quick,
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [wash, base],
          ),
          shape: RoundedSuperellipseBorder(borderRadius: radius),
        ),
        // Breeze 3.0.2: the outline is drawn over the card, so the thicker
        // one of the chosen card takes no room (it overflowed by 0.4 dp at
        // 130 % text in two panes).
        foregroundDecoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(
            borderRadius: radius,
            side: BorderSide(
              width: selected ? 1.2 : 0.6,
              color: selected
                  ? tint.withValues(alpha: 0.7)
                  : colorScheme.onSurface.withValues(alpha: dark ? 0.08 : 0.06),
            ),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: RoundedSuperellipseBorder(borderRadius: radius),
            onTap: onTap,
            child: content,
          ),
        ),
      ),
    );
  }
}
