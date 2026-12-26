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

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart'
    show ondeaSettingsSectionIcon, ondeaSettingsSelection;
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_capabilities.dart';
import 'package:musify/ongaku/tv/tv_hidden_settings.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';

/// The remote's Back inside a TV page, before the shell's: a handler
/// returns true when it used the key (e.g. Settings brings the remote back
/// to its categories).
abstract final class BreezeTvBack {
  static final _handlers = <bool Function()>[];

  static void add(bool Function() handler) => _handlers.add(handler);
  static void remove(bool Function() handler) => _handlers.remove(handler);

  /// Runs the handlers, newest first; true when one used the key.
  static bool handle() {
    for (final handler in _handlers.reversed.toList()) {
      if (handler()) return true;
    }
    return false;
  }
}

/// Breeze 3.0 (tv10): Paramètres on a TV, in two columns. The categories
/// on the left (the one under the remote shows on the right at once), the
/// rows of the category on the right, large. Right or OK goes into the
/// rows, Left (or Back) comes back to the categories; every row is reached
/// with the arrows and a switch turns with OK.
class BreezeTvSettings extends StatefulWidget {
  const BreezeTvSettings({
    super.key,
    required this.title,
    required this.sections,
    this.header,
    this.footer,
  });

  final String title;
  final List<OndeaSettingsSection> sections;
  final Widget? Function(BuildContext context, String sectionId)? header;
  final Widget? Function(BuildContext context, String sectionId)? footer;

  @override
  State<BreezeTvSettings> createState() => _BreezeTvSettingsState();
}

class _BreezeTvSettingsState extends State<BreezeTvSettings> {
  final _categories = FocusScopeNode(debugLabel: 'Breeze TV settings menu');
  final _rows = FocusScopeNode(debugLabel: 'Breeze TV settings rows');
  final _nodes = <String, FocusNode>{};
  final _rowsScroll = ScrollController();

  /// Breeze 3.1.1: a category whose rows are all hidden on a TV
  /// (tv_hidden_settings.dart) is not shown either.
  List<OndeaSettingsSection> get _sections =>
      widget.sections.where((s) => s.groups().isNotEmpty).toList();

  FocusNode _node(String id) =>
      _nodes[id] ??= FocusNode(debugLabel: 'Breeze TV settings $id');

  @override
  void initState() {
    super.initState();
    BreezeTvBack.add(_onBack);
    // Breeze 3.1.1: which rows this TV can use (file picker, browser).
    unawaited(BreezeTvCapabilities.probe());
    FocusManager.instance.addListener(_onFocus);
  }

  bool _centering = false;

  bool get _inside => _rows.hasFocus || _categories.hasFocus;

  /// Breeze 3.1.1: the row under the remote comes to the middle of the
  /// pane (Flutter only brings it to the edge, where a TV crops it: a
  /// slider at the bottom was half cut). Breeze 3.3: the category too (the
  /// last one was cut).
  void _onFocus() {
    if (_centering || !_inside) return;
    _centering = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _centering = false;
      final context = FocusManager.instance.primaryFocus?.context;
      if (!mounted || !_inside || context == null) return;
      unawaited(
        Scrollable.ensureVisible(
          context,
          alignment: 0.5,
          duration: const Duration(milliseconds: 120),
        ),
      );
    });
  }

  @override
  void dispose() {
    BreezeTvBack.remove(_onBack);
    FocusManager.instance.removeListener(_onFocus);
    for (final node in _nodes.values) {
      node.dispose();
    }
    _categories.dispose();
    _rows.dispose();
    _rowsScroll.dispose();
    super.dispose();
  }

  bool _onBack() {
    if (!mounted || !_rows.hasFocus) return false;
    _focusSelected();
    return true;
  }

  OndeaSettingsSection? _selected(String? id) {
    final sections = _sections;
    return sections.where((s) => s.key == id).firstOrNull ??
        sections.firstOrNull;
  }

  void _focusSelected() {
    final selected = _selected(ondeaSettingsSelection.value);
    if (selected != null) _node(selected.key).requestFocus();
  }

  /// Into the rows: the one last used, else the first.
  void _enterRows() {
    if (_rows.focusedChild != null) {
      _rows.requestFocus();
      return;
    }
    if (_rowsScroll.hasClients) _rowsScroll.jumpTo(0);
    final first = _rows.traversalDescendants
        .where((n) => n.canRequestFocus && n.context != null)
        .toList();
    if (first.isEmpty) return;
    first.sort((a, b) {
      final dy = a.rect.top.compareTo(b.rect.top);
      return dy != 0 ? dy : a.rect.left.compareTo(b.rect.left);
    });
    first.first.requestFocus();
  }

  KeyEventResult _onMenuKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final sections = _sections;
    final current = sections.indexWhere(
      (s) => _nodes[s.key]?.hasPrimaryFocus ?? false,
    );
    if (current < 0) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowDown && current < sections.length - 1) {
      _node(sections[current + 1].key).requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && current > 0) {
      _node(sections[current - 1].key).requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _enterRows();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      BreezeTvNavigation.toRail(context);
      return KeyEventResult.handled;
    }
    return key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Left from a row that does not use it (a slider does) goes back to the
  /// categories. Breeze 3.1.1: unless something sits on its left in the
  /// rows (a theme card, a segment of « Enchaînement »): the arrow goes
  /// there, so a horizontal choice is reached whole with the remote.
  KeyEventResult _onRowsKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      final focus = FocusManager.instance.primaryFocus;
      if (breezeTvInTextField(focus)) return KeyEventResult.ignored;
      if (focus != null && _hasLeftNeighbour(focus)) {
        return KeyEventResult.ignored;
      }
      _focusSelected();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether a control of the rows sits on the left of [focus], on the
  /// same line.
  bool _hasLeftNeighbour(FocusNode focus) {
    final Rect from;
    try {
      from = focus.rect;
    } on Object {
      return false;
    }
    for (final node in _rows.traversalDescendants) {
      if (node == focus || !node.canRequestFocus || node.context == null) {
        continue;
      }
      if (node is FocusScopeNode) continue;
      final Rect rect;
      try {
        rect = node.rect;
      } on Object {
        continue;
      }
      if (rect.isEmpty) continue;
      final onTheLeft = rect.right <= from.left + 1;
      final sameLine = rect.top < from.bottom - 1 && rect.bottom > from.top + 1;
      if (onTheLeft && sameLine) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Breeze 3.1.1: rows hidden on a TV come and go with what Android says
    // it can open (asked once, a moment after start).
    return ListenableBuilder(
      listenable: Listenable.merge([
        ondeaSettingsSelection,
        breezeTvHiddenSettingsChanges,
      ]),
      builder: (context, _) {
        final selectedId = ondeaSettingsSelection.value;
        final sections = _sections;
        final selected = _selected(selectedId);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 380,
              child: FocusScope(
                node: _categories,
                onKeyEvent: _onMenuKey,
                child: ListView(
                  key: const ValueKey('breeze-tv-settings-menu'),
                  padding: const EdgeInsets.fromLTRB(
                    TvMetrics.pageStart,
                    24,
                    20,
                    40,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Text(
                        widget.title,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    for (final section in sections)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _Category(
                          key: ValueKey('breeze-tv-settings-${section.key}'),
                          focusNode: _node(section.key),
                          autofocus: section.key == selected?.key,
                          icon: ondeaSettingsSectionIcon(section.key),
                          tint: section.tint,
                          title: section.title,
                          selected: section.key == selected?.key,
                          onFocus: () {
                            if (ondeaSettingsSelection.value != section.key) {
                              ondeaSettingsSelection.value = section.key;
                              _rows.focusedChild?.unfocus();
                              if (_rowsScroll.hasClients) _rowsScroll.jumpTo(0);
                            }
                          },
                          onTap: () => SchedulerBinding.instance
                              .addPostFrameCallback((_) => _enterRows()),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: FocusScope(
                node: _rows,
                onKeyEvent: _onRowsKey,
                child: selected == null
                    ? const SizedBox.shrink()
                    : _rowsPane(context, selected),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _rowsPane(BuildContext context, OndeaSettingsSection section) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView(
      key: ValueKey('breeze-tv-settings-rows-${section.key}'),
      controller: _rowsScroll,
      padding: const EdgeInsets.fromLTRB(28, 30, 56, 60),
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 18),
          child: Text(
            section.title,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        ?widget.header?.call(context, section.key),
        for (final (caption, items) in section.groups())
          OngakuSettingsGroup(
            key: ValueKey('group:${section.key}:$caption'),
            title: caption,
            tint: section.tint,
            children: [
              for (final item in items)
                KeyedSubtree(
                  key: ValueKey(item.id),
                  child: item.builder(context),
                ),
            ],
          ),
        // Breeze 3.1.1: the credits and sponsor cards are web links; a TV
        // with no browser leaves them out (nothing would open).
        if (BreezeTvCapabilities.browser.value)
          ?widget.footer?.call(context, section.key),
      ],
    );
  }
}

/// A category of the left column: its coloured icon and its name; the one
/// shown on the right is lit, the one under the remote fills.
class _Category extends StatelessWidget {
  const _Category({
    super.key,
    required this.focusNode,
    required this.autofocus,
    required this.icon,
    required this.tint,
    required this.title,
    required this.selected,
    required this.onFocus,
    required this.onTap,
  });

  final FocusNode focusNode;
  final bool autofocus;
  final IconData icon;
  final Color tint;
  final String title;
  final bool selected;
  final VoidCallback onFocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BreezeTvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: onTap,
      semanticLabel: title,
      onFocusChange: (focused) {
        if (focused) onFocus();
      },
      builder: (context, focused) {
        final ink = focused ? colorScheme.onPrimary : colorScheme.onSurface;
        return AnimatedScale(
          scale: focused ? 1.04 : 1,
          duration: OngakuMotion.quick,
          child: AnimatedContainer(
            duration: OngakuMotion.quick,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: focused
                  ? colorScheme.primary
                  : selected
                  ? colorScheme.onSurface.withValues(alpha: 0.1)
                  : Colors.transparent,
              // Breeze 3.1.1: no blurred shadow (a weak TV GPU redraws it at
              // every move); the fill says which one has the remote.
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: ShapeDecoration(
                    color: focused
                        ? Colors.white.withValues(alpha: 0.25)
                        : tint,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Icon(icon, size: 24, color: Colors.white),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 20,
                      fontWeight: focused || selected
                          ? FontWeight.w700
                          : FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
                if (selected && !focused)
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.onSurface.withValues(alpha: 0.5),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
