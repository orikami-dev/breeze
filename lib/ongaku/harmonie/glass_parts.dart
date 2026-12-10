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

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';

/// Breeze 2.3 « harmonie »: what goes on a glass panel, the same in the
/// song menu, the selection bar and the other sheets: compact action chips
/// (an icon over a short label), rows with hairlines, a title. They are the
/// player's menu pieces (lib/ongaku/lecteur/player_controls.dart) in the
/// theme's colours, so they read on light glass as well as dark.

/// The fill of a chip or a field on glass.
Color ondeaGlassFill(BuildContext context, {double strength = 1}) {
  final colorScheme = Theme.of(context).colorScheme;
  final dark = colorScheme.brightness == Brightness.dark;
  return colorScheme.onSurface.withValues(
    alpha: (dark ? 0.12 : 0.07) * strength,
  );
}

/// The hairline between rows on glass.
Color ondeaGlassHairline(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12);

/// An action as a compact chip: an icon over a short label that always
/// fits (it shrinks rather than being cut). [selected]: the action is on
/// (liked, downloaded). [semanticLabel]: the whole sentence for screen
/// readers and the tooltip when [label] is a short word.
class OndeaActionChip extends StatelessWidget {
  const OndeaActionChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.destructive = false,
    this.semanticLabel,
    this.height = 58,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final bool destructive;
  final String? semanticLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final accent = destructive ? colorScheme.error : colorScheme.primary;
    final onAccent = destructive ? colorScheme.onError : colorScheme.onPrimary;
    final fill = selected
        ? accent
        : destructive
        ? colorScheme.error.withValues(alpha: 0.14)
        : ondeaGlassFill(context);
    final iconColor = selected ? onAccent : accent;
    final textColor = selected
        ? onAccent
        : destructive
        ? colorScheme.error
        : colorScheme.onSurface;
    final chip = Semantics(
      button: true,
      enabled: enabled,
      selected: selected ? true : null,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: AnimatedContainer(
          duration: OngakuMotion.quick,
          height: height,
          decoration: ShapeDecoration(
            color: fill,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onTap!();
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 22, color: iconColor),
                    const SizedBox(height: 4),
                    // Never cut: a long word shrinks to the chip's width.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: textColor,
                          fontSize: 12.5,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                        ),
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
    final hint = semanticLabel;
    return hint == null || hint == label
        ? chip
        : Tooltip(message: hint, excludeFromSemantics: true, child: chip);
  }
}

/// Equal chips in rows. The number of columns follows the room: as many as
/// fit with at least [minChipWidth] each, at most [maxColumns], and rows as
/// even as possible (5 chips: 3 and 2, never 4 and 1).
class OndeaChipGrid extends StatelessWidget {
  const OndeaChipGrid({
    super.key,
    required this.children,
    this.maxColumns = 3,
    this.minChipWidth = 72,
    this.gap = 8,
  });

  final List<Widget> children;
  final int maxColumns;
  final double minChipWidth;
  final double gap;

  /// Columns for [count] chips in [width].
  static int columnsFor(
    int count,
    double width, {
    int maxColumns = 3,
    double minChipWidth = 72,
    double gap = 8,
  }) {
    if (count <= 0) return 1;
    final fit = math.max(1, ((width + gap) / (minChipWidth + gap)).floor());
    final most = math.min(count, math.min(maxColumns, fit));
    final rows = (count / most).ceil();
    // The fewest columns that keep that many rows: even rows.
    return math.max(1, (count / rows).ceil());
  }

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = columnsFor(
          children.length,
          constraints.maxWidth,
          maxColumns: maxColumns,
          minChipWidth: minChipWidth,
          gap: gap,
        );
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          alignment: WrapAlignment.center,
          children: [
            for (final child in children)
              // A hair under the share, so rounding never wraps a chip.
              SizedBox(width: width - 0.01, child: child),
          ],
        );
      },
    );
  }
}

/// Rows of a glass menu, with hairlines between them.
class OndeaMenuList extends StatelessWidget {
  const OndeaMenuList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final line = ondeaGlassHairline(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 0.5, color: line),
          children[i],
        ],
      ],
    );
  }
}

/// A row of a glass menu: the label, then its icon at the end. A long
/// label wraps on a second line and is cut after it; it never overflows.
class OndeaMenuRow extends StatelessWidget {
  const OndeaMenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.selected = false,
    this.subtitle,
  });

  final IconData? icon;
  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  /// A chosen value in a picker: accent colour and a check mark.
  final bool selected;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final base = destructive
        ? colorScheme.error
        : selected
        ? colorScheme.primary
        : colorScheme.onSurface;
    final color = base.withValues(alpha: enabled ? 1 : 0.38);
    final subtitle = this.subtitle;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected ? true : null,
      child: InkWell(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          color: color,
                          fontSize: 15,
                          height: 1.25,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      if (subtitle != null && subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            color: colorScheme.onSurface.withValues(
                              alpha: enabled ? 0.6 : 0.3,
                            ),
                            fontSize: 12.5,
                            height: 1.3,
                          ),
                        ),
                    ],
                  ),
                ),
                if (selected || icon != null) ...[
                  const SizedBox(width: 12),
                  Icon(
                    selected ? Icons.check_rounded : icon,
                    size: 20,
                    color: destructive || selected
                        ? color
                        : colorScheme.onSurface.withValues(
                            alpha: enabled ? 0.82 : 0.35,
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The title of a glass sheet or popover.
class OndeaSheetTitle extends StatelessWidget {
  const OndeaSheetTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final title = Semantics(
      header: true,
      child: Text(
        text,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: 'Inter',
          color: colorScheme.onSurface,
          fontSize: 17,
          height: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
      child: trailing == null
          ? title
          : Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 8),
                trailing!,
              ],
            ),
    );
  }
}
