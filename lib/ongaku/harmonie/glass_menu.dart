/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/semantics.dart' show SemanticsRole;
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/harmonie/glass_parts.dart';
import 'package:musify/ongaku/harmonie/glass_sheet.dart';

/// Breeze 2.3 « harmonie »: the small menus of the app (a page's ⋯, a
/// folder's, an episode's) on the same glass as the song menu, instead of
/// Material's flat popup.

/// Opens [items] (the entries of a Material popup menu, as they are) on a
/// glass popover next to [anchor], the context of the button. Completes
/// with the value of the row chosen, or null.
Future<T?> showOndeaGlassMenu<T>(
  BuildContext anchor, {
  required List<PopupMenuEntry<T>> items,
  double width = 264,
}) {
  if (items.isEmpty) return Future<T?>.value();
  return showOndeaGlassPopover<T>(
    anchor,
    width: width,
    padding: const EdgeInsets.symmetric(vertical: 6),
    builder: (context) => OndeaGlassMenu<T>(items: items),
  );
}

/// The rows of a glass menu, with a hairline between two rows.
class OndeaGlassMenu<T> extends StatelessWidget {
  const OndeaGlassMenu({super.key, required this.items});

  final List<PopupMenuEntry<T>> items;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hairline = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SizedBox(
        height: 0.5,
        child: ColoredBox(color: ondeaGlassHairline(context)),
      ),
    );
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item is PopupMenuDivider) {
        // A break between two groups: a wider gap around the line.
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: hairline,
          ),
        );
        continue;
      }
      if (i > 0 && items[i - 1] is! PopupMenuDivider) rows.add(hairline);
      rows.add(item);
    }
    final label = TextStyle(
      fontFamily: 'Inter',
      color: colorScheme.onSurface,
      fontSize: 15,
      height: 1.25,
      fontWeight: FontWeight.w500,
    );
    return PopupMenuTheme(
      data: PopupMenuThemeData(
        textStyle: label,
        labelTextStyle: WidgetStatePropertyAll(label),
      ),
      child: ListTileTheme.merge(
        contentPadding: EdgeInsets.zero,
        horizontalTitleGap: 12,
        minLeadingWidth: 24,
        minVerticalPadding: 4,
        visualDensity: VisualDensity.compact,
        tileColor: Colors.transparent,
        titleTextStyle: label,
        // Material's menu rows say they are menu items: they need a menu
        // above them for screen readers.
        child: Semantics(
          role: SemanticsRole.menu,
          container: true,
          explicitChildNodes: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// `PopupMenuButton` on glass: the same entries and the same callback,
/// shown by [showOndeaGlassMenu].
class OndeaGlassMenuButton<T> extends StatelessWidget {
  const OndeaGlassMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.icon,
    this.tooltip,
    this.iconSize,
    this.padding = const EdgeInsets.all(8),
    this.enabled = true,
    this.width = 264,
  });

  final List<PopupMenuEntry<T>> Function(BuildContext context) itemBuilder;
  final void Function(T value)? onSelected;
  final Widget? icon;
  final String? tooltip;
  final double? iconSize;
  final EdgeInsetsGeometry padding;
  final bool enabled;
  final double width;

  Future<void> _open(BuildContext context) async {
    final picked = await showOndeaGlassMenu<T>(
      context,
      items: itemBuilder(context),
      width: width,
    );
    if (picked != null) onSelected?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: icon ?? const Icon(Icons.more_horiz_rounded),
      iconSize: iconSize,
      padding: padding,
      tooltip: tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
      onPressed: enabled ? () => _open(context) : null,
    );
  }
}
