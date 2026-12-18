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

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/reglages_strings.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/reglages/settings_cards.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_settings.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/widgets/mini_player_bottom_space.dart';

// Breeze 2.3: Settings grouped like iOS Settings. The root page is the
// search field and a large card per category, filling the screen (two
// columns, or one card per line when narrow: settings_cards.dart); a
// category opens its own page
// (`/settings/section/<id>`) with its rows in small titled groups. From
// [ondeaSettingsTwoPaneWidth] (open foldable, tablet) the categories stay on
// the left and the chosen one shows on the right.

/// Width from which Settings shows two panes. The inner screen of a book
/// foldable is about 670 to 830 dp wide, whichever way it is held.
const ondeaSettingsTwoPaneWidth = 660.0;

/// The category shown on the right in two panes (null: the first one). It
/// outlives the page, so unfolding or rotating keeps the choice.
final ValueNotifier<String?> ondeaSettingsSelection = ValueNotifier(null);

/// Icon of a category row, by section id.
IconData ondeaSettingsSectionIcon(String id) => switch (id) {
  'playback' => FluentIcons.play_circle_24_regular,
  'sound' => FluentIcons.speaker_2_24_regular,
  'storage' => FluentIcons.storage_24_regular,
  'appearance' => FluentIcons.paint_brush_24_regular,
  'sources' => FluentIcons.cloud_24_regular,
  'about' => FluentIcons.info_24_regular,
  _ => FluentIcons.apps_list_24_regular,
};

/// The whole Settings body: root, category page or two panes, depending on
/// the width and on [sectionId].
class OndeaSettingsBrowser extends StatefulWidget {
  const OndeaSettingsBrowser({
    super.key,
    required this.title,
    required this.showBack,
    required this.sections,
    required this.query,
    required this.searchField,
    required this.searchResults,
    required this.onOpenSection,
    this.sectionId,
    this.header,
    this.footer,
    this.cardValue,
    this.maxContentWidth,
  });

  /// "Réglages".
  final String title;

  /// A back chevron above the title (the page was pushed).
  final bool showBack;
  final List<OndeaSettingsSection> sections;
  final String query;
  final Widget searchField;

  /// The rows matching [query], from every category.
  final Widget searchResults;

  /// Opens the page of a category (narrow screens).
  final ValueChanged<String> onOpenSection;

  /// This page shows one category (null: the root).
  final String? sectionId;

  /// Shown above a category's rows (Breeze's banner on « À propos et
  /// aide »).
  final Widget? Function(BuildContext context, String sectionId)? header;

  /// Shown under a category's rows (the credits and the sponsor cards under
  /// « À propos et aide »).
  final Widget? Function(BuildContext context, String sectionId)? footer;

  /// Opens the category [sectionId] from a row (a search hit): in the right
  /// pane when there are two, else on its own page. True when it went to
  /// the right pane, where the search must then be cleared to show it.
  static bool openSection(BuildContext context, String sectionId) {
    final scope = context.getInheritedWidgetOfExactType<_OndeaSettingsScope>();
    if (scope == null) return false;
    ondeaSettingsSelection.value = sectionId;
    if (!scope.wide) scope.onOpenSection(sectionId);
    return scope.wide;
  }

  /// The live value on a category's card (the theme in use...), or null.
  final Widget? Function(BuildContext context, String sectionId)? cardValue;

  /// Narrow layout only: content width cap (desktop windows).
  final double? maxContentWidth;

  @override
  State<OndeaSettingsBrowser> createState() => _OndeaSettingsBrowserState();
}

class _OndeaSettingsBrowserState extends State<OndeaSettingsBrowser> {
  bool _popping = false;

  /// Side margins of the left pane (narrower than a page's).
  static const _paneMargin = 20.0;

  List<OndeaSettingsSection> get _sections =>
      widget.sections.where((s) => s.items.isNotEmpty).toList();

  OndeaSettingsSection? _find(String? id) {
    if (id == null) return null;
    for (final section in _sections) {
      if (section.key == id) return section;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    // Breeze 3.0: on a TV, two columns for the remote (lib/ongaku/tv/).
    if (BreezeTv.active.value) {
      return BreezeTvSettings(
        title: widget.title,
        sections: widget.sections,
        header: widget.header,
        footer: widget.footer,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= ondeaSettingsTwoPaneWidth;
        final own = _find(widget.sectionId);
        final Widget body;
        if (wide) {
          if (own != null) _leaveForTwoPanes(own.key);
          body = _twoPanes(context, constraints.maxWidth);
        } else if (own != null) {
          body = _categoryPage(context, own);
        } else {
          body = _rootPage(context);
        }
        return _OndeaSettingsScope(
          wide: wide,
          onOpenSection: widget.onOpenSection,
          child: body,
        );
      },
    );
  }

  /// A category page pushed on a narrow screen that becomes wide (the
  /// phone is unfolded): the root behind it shows both panes, with this
  /// category chosen.
  void _leaveForTwoPanes(String id) {
    final route = ModalRoute.of(context);
    if (_popping || route == null || !route.isCurrent || !route.canPop) {
      return;
    }
    _popping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ondeaSettingsSelection.value = id;
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Widget _scroll(
    BuildContext context,
    Widget child, {
    double? maxWidth,
    bool start = false,
    double? margin,
  }) {
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.symmetric(
        horizontal: margin ?? ongakuPageMargin(context),
        vertical: 20,
      ),
      child: maxWidth == null
          ? child
          : Align(
              alignment: start
                  ? AlignmentDirectional.topStart
                  : Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: child,
              ),
            ),
    );
  }

  Widget _page(BuildContext context, String title, Widget content) {
    return Column(
      children: [
        OngakuLargeTitle(title: title, showBack: widget.showBack),
        Expanded(
          child: _scroll(context, content, maxWidth: widget.maxContentWidth),
        ),
      ],
    );
  }

  /// Height of the search field and the room around it, above the cards.
  static const _searchBlock = 56.0 + 22;

  List<OndeaCategoryCardData> _cards(BuildContext context) {
    final strings = ReglagesStrings.of(context);
    return [
      for (final section in _sections)
        OndeaCategoryCardData(
          id: section.key,
          title: section.title,
          icon: ondeaSettingsSectionIcon(section.key),
          tint: section.tint,
          summary: strings.summary(section.key),
          value: widget.cardValue?.call(context, section.key),
        ),
    ];
  }

  /// The cards in [width] x [height] (the whole scrolling area: the search
  /// field and the margins come off).
  Widget _grid(
    BuildContext context, {
    required double width,
    required double height,
    required ValueChanged<String> onTap,
    String? selectedId,
    bool list = false,
  }) {
    final cards = _cards(context);
    final room =
        height -
        40 - // the scroll view's padding
        _searchBlock -
        20 -
        MediaQuery.paddingOf(context).bottom;
    return OndeaCategoryGrid(
      cards: cards,
      layout: OndeaCardLayout.of(
        count: cards.length,
        width: width,
        height: room,
        forceList: list,
        textScale: MediaQuery.textScalerOf(context).scale(14) / 14,
      ),
      selectedId: selectedId,
      onTap: onTap,
    );
  }

  Widget _rootPage(BuildContext context) {
    return Column(
      children: [
        OngakuLargeTitle(title: widget.title, showBack: widget.showBack),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final margin = ongakuPageMargin(context);
              final maxWidth = widget.maxContentWidth;
              final width = math.min(
                constraints.maxWidth - 2 * margin,
                maxWidth ?? double.infinity,
              );
              return _scroll(
                context,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    widget.searchField,
                    const SizedBox(height: 22),
                    if (widget.query.trim().isEmpty)
                      _grid(
                        context,
                        width: width,
                        height: constraints.maxHeight,
                        onTap: (id) {
                          ondeaSettingsSelection.value = id;
                          widget.onOpenSection(id);
                        },
                      )
                    else
                      widget.searchResults,
                    const SizedBox(height: 20),
                    const MiniPlayerBottomSpace(),
                  ],
                ),
                maxWidth: maxWidth,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _categoryPage(BuildContext context, OndeaSettingsSection section) {
    return _page(
      context,
      section.title,
      _CategoryRows(
        key: ValueKey('ondea-settings-rows-${section.key}'),
        section: section,
        header: widget.header?.call(context, section.key),
        footer: widget.footer?.call(context, section.key),
      ),
    );
  }

  Widget _twoPanes(BuildContext context, double width) {
    final colorScheme = Theme.of(context).colorScheme;
    final sections = _sections;
    // Room for the cards' summaries and the search hint (it was cut at
    // 280 dp on the open Fold).
    final leftWidth = (width * 0.45).clamp(300.0, 400.0);
    return ValueListenableBuilder<String?>(
      valueListenable: ondeaSettingsSelection,
      builder: (context, selectedId, _) {
        // A category page about to leave shows its own category meanwhile.
        final selected =
            (_popping ? _find(widget.sectionId) : null) ??
            _find(selectedId) ??
            _find(widget.sectionId) ??
            (sections.isEmpty ? null : sections.first);
        final searching = widget.query.trim().isNotEmpty;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const ValueKey('ondea-settings-pane-categories'),
              width: leftWidth,
              child: Column(
                children: [
                  OngakuLargeTitle(
                    title: widget.title,
                    showBack: widget.showBack,
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => _scroll(
                        context,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            widget.searchField,
                            const SizedBox(height: 22),
                            _grid(
                              context,
                              width: constraints.maxWidth - 2 * _paneMargin,
                              height: constraints.maxHeight,
                              list: true,
                              selectedId: searching ? null : selected?.key,
                              onTap: (id) {
                                FocusScope.of(context).unfocus();
                                ondeaSettingsSelection.value = id;
                              },
                            ),
                            const SizedBox(height: 20),
                            const MiniPlayerBottomSpace(),
                          ],
                        ),
                        margin: _paneMargin,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            VerticalDivider(
              width: 0.5,
              thickness: 0.5,
              color: colorScheme.onSurface.withValues(alpha: 0.12),
            ),
            Expanded(
              key: const ValueKey('ondea-settings-pane-rows'),
              child: Column(
                children: [
                  OngakuLargeTitle(
                    title: searching
                        ? ReglagesStrings.of(context).results
                        : selected?.title ?? '',
                  ),
                  Expanded(
                    child: _scroll(
                      context,
                      searching || selected == null
                          ? widget.searchResults
                          : _CategoryRows(
                              key: ValueKey(
                                'ondea-settings-rows-${selected.key}',
                              ),
                              section: selected,
                              header: widget.header?.call(
                                context,
                                selected.key,
                              ),
                              footer: widget.footer?.call(
                                context,
                                selected.key,
                              ),
                            ),
                      maxWidth: 720,
                      // Lined up with the pane's title.
                      start: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// What a row below the browser needs to open a category.
class _OndeaSettingsScope extends InheritedWidget {
  const _OndeaSettingsScope({
    required this.wide,
    required this.onOpenSection,
    required super.child,
  });

  final bool wide;
  final ValueChanged<String> onOpenSection;

  @override
  bool updateShouldNotify(_OndeaSettingsScope oldWidget) =>
      wide != oldWidget.wide;
}

/// A category's rows, in its small titled groups.
class _CategoryRows extends StatelessWidget {
  const _CategoryRows({
    super.key,
    required this.section,
    this.header,
    this.footer,
  });

  final OndeaSettingsSection section;
  final Widget? header;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?header,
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
        ?footer,
        const SizedBox(height: 20),
        const MiniPlayerBottomSpace(),
      ],
    );
  }
}
