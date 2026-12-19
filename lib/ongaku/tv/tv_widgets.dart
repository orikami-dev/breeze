/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 (tv10): the building blocks of the remote-first TV pages.
///
/// * [BreezeTvPage]: a page of rows. Up and Down go from row to row (each
///   row keeps the card it had), Left and Right stay inside a row, Left on
///   the first card opens the rail. The page scrolls so the row in focus
///   keeps the same place on the screen.
/// * [BreezeTvRow]: a row of the page, a shelf of large cards scrolled
///   sideways (the card in focus stays on the left) or any widget whose
///   focusable parts are [BreezeTvRowItem]s (the hero's buttons).
/// * [BreezeTvPressable]: OK runs `onTap`; a long press on OK, or the
///   remote's menu key, runs `onMenu` (the action list).
/// * [BreezeTvCard], [BreezeTvButton], [BreezeTvRoundButton]: the focused
///   one grows and lifts; they draw their own focus, so the app's ring
///   leaves them alone.
library;

import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/tv/tv_shell.dart' show breezeTvFirstFocus;

/// Sizes for a screen seen from the sofa (960 x 540 dp).
///
/// Breeze 3.1.1: a little smaller than in 3.0/3.1 (« l'app remplit trop
/// d'espace »): five to six square cards in a row, every page inside the
/// TV's safe area (the shell and [BreezeTvPage] keep the 5 % margins).
abstract final class TvMetrics {
  /// Left margin of a page's titles and rows, beside the slim rail.
  static const double pageStart = 24;

  /// Right margin of a page's titles (the safe area is the shell's).
  static const double pageEnd = 8;

  /// Square card.
  static const double card = 124;

  /// Wide card (moods, genres, collections: 2:1 or 1.6:1).
  static const double wideCard = 196;

  /// Space between two cards.
  static const double gap = 18;

  /// How much the card in focus grows.
  static const double focusScale = 1.08;

  /// Long press on OK.
  static const Duration longPress = Duration(milliseconds: 550);

  /// Where the row in focus sits, from the top of the page.
  static const double band = 20;

  static const double rowTitle = 18;
  static const double heroTitle = 30;
}

/// Focus nodes that draw their own focus (cards, buttons): no ring.
final Expando<bool> _selfDrawn = Expando<bool>('breeze-tv-self-drawn');

/// Marks [node] as drawing its own focus.
void breezeTvMarkSelfDrawn(FocusNode node) => _selfDrawn[node] = true;

/// Whether [node] draws its own focus (BreezeTvFocusRing skips it).
bool breezeTvDrawsOwnFocus(FocusNode? node) =>
    node != null && (_selfDrawn[node] ?? false);

bool _isOk(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.select ||
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.numpadEnter ||
    key == LogicalKeyboardKey.gameButtonA;

bool _isMenu(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.contextMenu || key == LogicalKeyboardKey.info;

/// Whether the focus is in a text field (Left and Right move its caret).
bool breezeTvInTextField(FocusNode? node) =>
    node?.context?.widget is EditableText ||
    node?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

// ---------------------------------------------------------------- page

/// A TV page: [children] (rows and titles) in a vertical scroll, the remote
/// moving from row to row.
class BreezeTvPage extends StatefulWidget {
  const BreezeTvPage({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.only(top: 6, bottom: 40),
    this.lazyCount = 0,
    this.lazyBuilder,
    this.footer = const [],
    this.band = TvMetrics.band,
    this.keepStart = false,
  });

  final List<Widget> children;
  final EdgeInsets padding;

  /// Breeze 3.1: [lazyCount] rows built by [lazyBuilder] when they come
  /// into view, after [children] (the songs of a playlist, the lines of a
  /// grid), then [footer]. Each is a [BreezeTvRow].
  final int lazyCount;
  final IndexedWidgetBuilder? lazyBuilder;
  final List<Widget> footer;

  /// Where the row in focus sits, from the top of the page (a list keeps a
  /// few rows in view above the one in focus).
  final double band;

  /// Breeze 3.1: the page stays at its start while the row in focus fits
  /// whole on the screen from there (the header of a playlist stays in
  /// view over its first songs).
  final bool keepStart;

  /// The page the remote is on, or the one in view: brings the remote back
  /// into it (from the rail). False when no TV page is in view.
  static bool focusVisible() {
    for (final page in _BreezeTvPageState._pages.toList().reversed) {
      if (page._showing) {
        page.focusContent();
        return true;
      }
    }
    return false;
  }

  @override
  State<BreezeTvPage> createState() => _BreezeTvPageState();
}

class _BreezeTvPageState extends State<BreezeTvPage> {
  static final _pages = <_BreezeTvPageState>{};

  final _scroll = ScrollController();
  final _rows = <_BreezeTvRowState>{};
  _BreezeTvRowState? _lastRow;

  bool get _showing {
    if (!mounted) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    final route = ModalRoute.of(context);
    return route == null || route.isCurrent;
  }

  @override
  void initState() {
    super.initState();
    _pages.add(this);
    // The route takes the remote a moment after its first frame.
    _claimFocus(tries: 3);
  }

  @override
  void dispose() {
    _pages.remove(this);
    _scroll.dispose();
    super.dispose();
  }

  void _add(_BreezeTvRowState row) {
    _rows.add(row);
    _claimFocus();
  }

  bool _claiming = false;

  /// Breeze 3.1.1: a page opened (or whose rows just came in) while the
  /// remote is on nothing in it (its route, no widget: a page without a
  /// button that takes it first, rows still loading) takes the remote: its
  /// first row, else its first focusable widget, else the rail (an empty
  /// page). Before, the arrows did nothing on such a page (« buggy »).
  void _claimFocus({int tries = 1}) {
    if (_claiming) return;
    _claiming = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _claiming = false;
      if (!mounted || !_showing) return;
      final focused = FocusManager.instance.primaryFocus;
      final scope = FocusScope.of(context);
      final lost =
          focused == null ||
          (focused is FocusScopeNode &&
              (identical(focused, scope) || scope.ancestors.contains(focused)));
      if (!lost) {
        // Still on the page left (the new route takes the remote after
        // this frame): look again on the next one.
        final here =
            identical(focused, scope) || focused.ancestors.contains(scope);
        if (!here && tries > 1) _claimFocus(tries: tries - 1);
        return;
      }
      if (_ordered.isNotEmpty) {
        focusContent();
        return;
      }
      final first = breezeTvFirstFocus(scope);
      if (first != null) {
        first.requestFocus();
      } else if (_rows.isEmpty) {
        _railLentBy = ModalRoute.of(context);
        BreezeTvNavigation.toRail(context);
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// The empty page that gave the remote to the rail: when it is closed
  /// (Back), the page under it takes the remote back (it would stay on the
  /// rail).
  static Route<Object?>? _railLentBy;

  bool? _wasCurrent;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (current && _wasCurrent == false) _shownAgain();
    _wasCurrent = current;
  }

  void _shownAgain() {
    final lender = _railLentBy;
    // Still open (another tab was chosen, then this one again): nothing.
    if (lender == null || lender == ModalRoute.of(context) || lender.isActive) {
      return;
    }
    _railLentBy = null;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_showing) return;
      final focused = FocusManager.instance.primaryFocus;
      final scope = FocusScope.of(context);
      if (focused != null &&
          (identical(focused, scope) || focused.ancestors.contains(scope)) &&
          focused is! FocusScopeNode) {
        return;
      }
      focusContent();
    });
  }

  void _remove(_BreezeTvRowState row) {
    _rows.remove(row);
    if (_lastRow == row) _lastRow = null;
  }

  /// The rows that can take the remote, top to bottom.
  List<_BreezeTvRowState> get _ordered {
    final rows = [
      for (final row in _rows)
        if (row.mounted && row.count > 0 && row._top != null) row,
    ]..sort((a, b) => a._top!.compareTo(b._top!));
    return rows;
  }

  void focusContent() {
    final last = _lastRow;
    if (last != null && last.mounted && last.count > 0) {
      last.focusRemembered();
      return;
    }
    _ordered.firstOrNull?.focusRemembered();
  }

  _BreezeTvRowState? _rowOf(FocusNode? node) {
    if (node == null) return null;
    for (final row in _rows) {
      if (row._indexOf(node) != null) return row;
    }
    return null;
  }

  void _rowFocused(_BreezeTvRowState row) {
    _lastRow = row;
    // Breeze 3.1: after the next layout (the focus may move while the page
    // is being built, a lazy row may have just come in).
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && row.mounted && _lastRow == row) _reveal(row);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Scrolls so [row] sits in the band near the top (the first rows, near
  /// the top of the page, leave the page at its start).
  void _reveal(_BreezeTvRowState row) {
    if (!_scroll.hasClients) return;
    final box = row.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final position = _scroll.position;
    // The first row keeps the page at its start, with its title in view.
    final first = _ordered.firstOrNull == row;
    final top = viewport.getOffsetToReveal(box, 0).offset;
    final fitsAtStart =
        widget.keepStart &&
        top + box.size.height <= position.viewportDimension - 16;
    final target = first || fitsAtStart
        ? 0.0
        : (top - widget.band).clamp(0.0, position.maxScrollExtent);
    if ((target - position.pixels).abs() < 1) return;
    // Breeze 3.1.1: a short glide (a jump would lose the eye, a long one
    // costs frames on a TV's graphics chip).
    _scroll.animateTo(
      target,
      duration: BreezeTvMotion.scroll,
      curve: OngakuMotion.curve,
    );
  }

  /// In a row of buttons that wrapped on several lines, the item of the
  /// line below (or above) [index] nearest to it; null when there is none.
  int? _lineInRow(_BreezeTvRowState row, int index, {required bool down}) {
    if (row.widget.child == null || row.widget.grid) return null;
    Rect? rectOf(int i) {
      final box = row._nodes[i]?.context?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return null;
      return box.localToGlobal(Offset.zero) & box.size;
    }

    final from = rectOf(index);
    if (from == null) return null;
    int? best;
    var bestScore = double.infinity;
    for (var i = 0; i < row.count; i++) {
      if (i == index) continue;
      final rect = rectOf(i);
      if (rect == null) continue;
      final beyond = down
          ? rect.top >= from.bottom - 1
          : rect.bottom <= from.top + 1;
      if (!beyond) continue;
      final score =
          (rect.center.dy - from.center.dy).abs() * 4 +
          (rect.center.dx - from.center.dx).abs();
      if (score < bestScore) {
        bestScore = score;
        best = i;
      }
    }
    return best;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    final row = _rowOf(focused);
    if (row == null) return KeyEventResult.ignored;
    final index = row._indexOf(focused!)!;
    final key = event.logicalKey;
    final text = breezeTvInTextField(focused);
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (text) return KeyEventResult.ignored;
      if (index > 0) {
        row.focusIndex(index - 1);
      } else {
        BreezeTvNavigation.toRail(context);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (text) return KeyEventResult.ignored;
      if (index < row.count - 1) row.focusIndex(index + 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      // Breeze 3.1: buttons on two lines (a header at large text): Down
      // goes to the line below first.
      final below = _lineInRow(
        row,
        index,
        down: key == LogicalKeyboardKey.arrowDown,
      );
      if (below != null) {
        row.focusIndex(below);
        return KeyEventResult.handled;
      }
      final rows = _ordered;
      final at = rows.indexOf(row);
      final next = key == LogicalKeyboardKey.arrowUp ? at - 1 : at + 1;
      if (at >= 0 && next >= 0 && next < rows.length) {
        // Breeze 3.1: the lines of a grid keep the column.
        if (row.widget.grid && rows[next].widget.grid) {
          rows[next].focusIndex(index);
        } else {
          rows[next].focusRemembered();
        }
      } else if (at == 0 && key == LogicalKeyboardKey.arrowUp) {
        // Already at the top: the page comes back to its start.
        if (_scroll.hasClients && _scroll.offset > 0) {
          _scroll.animateTo(
            0,
            duration: BreezeTvMotion.scroll,
            curve: OngakuMotion.curve,
          );
        }
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final lazyBuilder = widget.lazyBuilder;
    final Widget scroll;
    if (lazyBuilder == null || widget.lazyCount == 0) {
      scroll = SingleChildScrollView(
        controller: _scroll,
        padding: widget.padding,
        clipBehavior: Clip.none,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...widget.children, ...widget.footer],
        ),
      );
    } else {
      // Breeze 3.1: a long list stays lazy; rows a little below the
      // screen are ready for the remote.
      scroll = CustomScrollView(
        controller: _scroll,
        clipBehavior: Clip.none,
        scrollCacheExtent: const ScrollCacheExtent.pixels(600),
        slivers: [
          SliverPadding(
            padding: widget.padding.copyWith(bottom: 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.children,
              ),
            ),
          ),
          SliverList.builder(
            itemCount: widget.lazyCount,
            itemBuilder: lazyBuilder,
          ),
          SliverPadding(
            padding: EdgeInsets.only(bottom: widget.padding.bottom),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: widget.footer,
              ),
            ),
          ),
        ],
      );
    }
    // Breeze 3.1.1: the page scrolls inside the TV's safe area (in the
    // shell, the page itself is in it; elsewhere, the screen's insets),
    // and the rows fade out at its lower edge instead of being cut.
    final safe = MediaQuery.paddingOf(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: _PageScope(
        state: this,
        child: Padding(
          padding: EdgeInsets.only(top: safe.top, bottom: safe.bottom),
          child: ClipRect(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              removeBottom: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  scroll,
                  // A gradient drawn over the page (no layer, no mask).
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 22,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              background.withValues(alpha: 0),
                              background,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageScope extends InheritedWidget {
  const _PageScope({required this.state, required super.child});

  final _BreezeTvPageState state;

  @override
  bool updateShouldNotify(_PageScope old) => old.state != state;
}

/// What the shell lends to the pages: the way to the rail.
class BreezeTvNavigation extends InheritedWidget {
  const BreezeTvNavigation({
    super.key,
    required this.onRail,
    required super.child,
  });

  final VoidCallback onRail;

  /// Opens the rail (Left on the first card of a row). Nothing outside the
  /// TV shell.
  static void toRail(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BreezeTvNavigation>()?.onRail();

  @override
  bool updateShouldNotify(BreezeTvNavigation old) => old.onRail != onRail;
}

// ---------------------------------------------------------------- rows

/// A row of a [BreezeTvPage].
///
/// [BreezeTvRow.shelf]: a title and [itemCount] cards [itemWidth] wide,
/// built when they come into view; the card in focus is moved to the left.
/// [BreezeTvRow.custom]: any [child]; its focusable parts are
/// [BreezeTvRowItem]s numbered 0 to [itemCount] - 1.
class BreezeTvRow extends StatefulWidget {
  const BreezeTvRow.shelf({
    super.key,
    this.title,
    required this.itemCount,
    required this.itemWidth,
    required this.height,
    required IndexedWidgetBuilder this.itemBuilder,
  }) : child = null,
       grid = false;

  const BreezeTvRow.custom({
    super.key,
    required this.itemCount,
    required Widget this.child,
    this.grid = false,
  }) : title = null,
       itemWidth = 0,
       height = 0,
       itemBuilder = null;

  final String? title;
  final int itemCount;
  final double itemWidth;

  /// Height of the shelf (cards, their titles and the room to grow).
  final double height;
  final IndexedWidgetBuilder? itemBuilder;
  final Widget? child;

  /// Breeze 3.1: a line of a grid: Up and Down keep the column.
  final bool grid;

  /// The node of the [BreezeTvRowItem] around [context], if any.
  static FocusNode? nodeOf(BuildContext context) {
    final item = context.dependOnInheritedWidgetOfExactType<_ItemScope>();
    return item?.row._node(item.index);
  }

  @override
  State<BreezeTvRow> createState() => _BreezeTvRowState();
}

class _BreezeTvRowState extends State<BreezeTvRow> {
  /// Room left of the first card for it to grow when in focus; less than
  /// [TvMetrics.gap], so the card before it is hidden once scrolled away.
  static const double _growRoom = 14;

  final _nodes = <int, FocusNode>{};
  final _scroll = ScrollController();
  _BreezeTvPageState? _page;
  int _remembered = 0;

  int get count => widget.itemCount;

  double get _extent => widget.itemWidth + TvMetrics.gap;

  double? get _top {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero).dy;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final page = context.getInheritedWidgetOfExactType<_PageScope>()?.state;
    if (page != _page) {
      _page?._remove(this);
      _page = page?.._add(this);
    }
  }

  @override
  void didUpdateWidget(BreezeTvRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_remembered >= count) _remembered = count == 0 ? 0 : count - 1;
  }

  @override
  void dispose() {
    _page?._remove(this);
    for (final node in _nodes.values) {
      node.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  FocusNode _node(int index) => _nodes[index] ??= _newNode(index);

  FocusNode _newNode(int index) {
    final node = FocusNode(debugLabel: 'Breeze TV item $index');
    node.addListener(() {
      if (node.hasPrimaryFocus && mounted) _focused(index);
    });
    return node;
  }

  int? _indexOf(FocusNode node) {
    for (final entry in _nodes.entries) {
      if (entry.value == node) return entry.key;
    }
    return null;
  }

  void _focused(int index) {
    _remembered = index;
    _revealItem(index);
    _page?._rowFocused(this);
  }

  double _offsetOf(int index) {
    final max = _scroll.hasClients
        ? _scroll.position.maxScrollExtent
        : double.infinity;
    return (index * _extent).clamp(0.0, max);
  }

  void _revealItem(int index) {
    if (widget.itemBuilder == null || !_scroll.hasClients) return;
    final target = _offsetOf(index);
    if ((target - _scroll.offset).abs() < 1) return;
    _scroll.animateTo(
      target,
      duration: BreezeTvMotion.scroll,
      curve: OngakuMotion.curve,
    );
  }

  void focusRemembered() => focusIndex(_remembered);

  void focusIndex(int index) {
    if (count == 0) return;
    index = index.clamp(0, count - 1);
    final node = _node(index);
    if (node.context != null) {
      node.requestFocus();
      return;
    }
    // Not built yet (out of view): bring it into view first.
    if (_scroll.hasClients) _scroll.jumpTo(_offsetOf(index));
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    if (child != null) {
      // Breeze 3.1.1: a row is drawn again alone when its focus moves.
      return _RowScope(
        row: this,
        child: RepaintBoundary(child: child),
      );
    }
    // A shelf with nothing in it takes no room (no lonely title).
    if (count == 0) return _RowScope(row: this, child: const SizedBox.shrink());
    final title = widget.title;
    final colorScheme = Theme.of(context).colorScheme;
    return _RowScope(
      row: this,
      child: RepaintBoundary(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TvMetrics.pageStart,
                  10,
                  TvMetrics.pageEnd,
                  0,
                ),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: TvMetrics.rowTitle,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
            // The shelf is clipped a little before the margin: the card that
            // has scrolled away on the left does not show a sliver, and the
            // card in focus has room to grow.
            Container(
              height: widget.height,
              padding: const EdgeInsets.only(
                left: TvMetrics.pageStart - _growRoom,
              ),
              child: ListView.builder(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(
                  _growRoom,
                  0,
                  TvMetrics.pageEnd,
                  0,
                ),
                itemExtent: _extent,
                itemCount: count,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(right: TvMetrics.gap),
                  child: Center(
                    child: _ItemScope(
                      row: this,
                      index: index,
                      child: Builder(
                        builder: (context) =>
                            widget.itemBuilder!(context, index),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowScope extends InheritedWidget {
  const _RowScope({required this.row, required super.child});

  final _BreezeTvRowState row;

  @override
  bool updateShouldNotify(_RowScope old) => old.row != row;
}

class _ItemScope extends InheritedWidget {
  const _ItemScope({
    required this.row,
    required this.index,
    required super.child,
  });

  final _BreezeTvRowState row;
  final int index;

  @override
  bool updateShouldNotify(_ItemScope old) =>
      old.row != row || old.index != index;
}

/// Item [index] of the [BreezeTvRow.custom] around it: the focusable
/// widget inside takes its node from [BreezeTvRow.nodeOf].
class BreezeTvRowItem extends StatelessWidget {
  const BreezeTvRowItem({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final row = context.getInheritedWidgetOfExactType<_RowScope>()?.row;
    if (row == null) return child;
    return _ItemScope(row: row, index: index, child: child);
  }
}

// ---------------------------------------------------------------- pressable

/// OK (on release, before [TvMetrics.longPress]) runs [onTap]; holding OK
/// or the menu key runs [onMenu]. A tap and a long press do the same with a
/// finger or a mouse. [builder] draws it, focused or not.
class BreezeTvPressable extends StatefulWidget {
  const BreezeTvPressable({
    super.key,
    required this.builder,
    this.onTap,
    this.onMenu,
    this.focusNode,
    this.autofocus = false,
    this.semanticLabel,
    this.onFocusChange,
  });

  final Widget Function(BuildContext context, bool focused) builder;
  final VoidCallback? onTap;
  final VoidCallback? onMenu;

  /// The node to use (else the [BreezeTvRowItem]'s, else its own).
  final FocusNode? focusNode;
  final bool autofocus;
  final String? semanticLabel;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<BreezeTvPressable> createState() => _BreezeTvPressableState();
}

class _BreezeTvPressableState extends State<BreezeTvPressable> {
  FocusNode? _own;
  FocusNode? _node;
  bool _focused = false;
  bool _down = false;
  bool _longDone = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attach();
  }

  @override
  void didUpdateWidget(BreezeTvPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _attach();
  }

  void _attach() {
    final node =
        widget.focusNode ??
        BreezeTvRow.nodeOf(context) ??
        (_own ??= FocusNode(debugLabel: 'Breeze TV pressable'));
    if (node == _node) return;
    _node?.removeListener(_onFocus);
    _node = node..addListener(_onFocus);
    _selfDrawn[node] = true;
    _focused = node.hasPrimaryFocus;
  }

  void _onFocus() {
    final focused = _node?.hasPrimaryFocus ?? false;
    if (focused == _focused || !mounted) return;
    if (!focused) _cancel();
    setState(() => _focused = focused);
    widget.onFocusChange?.call(focused);
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
    _down = false;
  }

  @override
  void dispose() {
    _cancel();
    _node?.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_isMenu(key)) {
      if (event is KeyDownEvent && widget.onMenu != null) {
        widget.onMenu!();
        return KeyEventResult.handled;
      }
      return widget.onMenu == null
          ? KeyEventResult.ignored
          : KeyEventResult.handled;
    }
    if (!_isOk(key)) return KeyEventResult.ignored;
    final onMenu = widget.onMenu;
    if (event is KeyDownEvent) {
      if (onMenu == null) {
        widget.onTap?.call();
        return KeyEventResult.handled;
      }
      _down = true;
      _longDone = false;
      _timer?.cancel();
      _timer = Timer(TvMetrics.longPress, () {
        _timer = null;
        if (!_down || !mounted) return;
        _longDone = true;
        HapticFeedback.mediumImpact();
        onMenu();
      });
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    // Key up: a short press is a tap. A release without its press (the
    // press happened elsewhere and moved the focus here) does nothing.
    if (!_down) return KeyEventResult.handled;
    final long = _longDone;
    _cancel();
    if (!long) widget.onTap?.call();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: Focus(
        focusNode: _node,
        autofocus: widget.autofocus,
        onKeyEvent: _onKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onMenu,
          child: widget.builder(context, _focused),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- cards

/// A large card: its artwork, which grows and lifts in focus, and its title
/// and subtitle, shown under the card in focus only (the others dim a
/// little).
class BreezeTvCard extends StatelessWidget {
  const BreezeTvCard({
    super.key,
    required this.artwork,
    required this.title,
    this.subtitle,
    this.width = TvMetrics.card,
    this.aspectRatio = 1,
    this.round = false,
    this.onTap,
    this.onMenu,
    this.autofocus = false,
    this.focusNode,
  });

  final Widget artwork;
  final String title;
  final String? subtitle;
  final double width;

  /// Width / height of the artwork.
  final double aspectRatio;

  /// Round artwork (artists).
  final bool round;
  final VoidCallback? onTap;
  final VoidCallback? onMenu;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Height of a shelf of these cards, with their titles and the room to
  /// grow.
  static double shelfHeight(
    BuildContext context, {
    double width = TvMetrics.card,
    double aspectRatio = 1,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final art = width / aspectRatio;
    return art * TvMetrics.focusScale +
        10 +
        // Room above and below for the rim of the card in focus.
        12 +
        scaler.scale(15) * 1.3 +
        scaler.scale(13) * 1.3 +
        10;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final height = width / aspectRatio;
    final radius = round ? height / 2 : 14.0;
    final rim = dark ? Colors.white : colorScheme.primary;
    return BreezeTvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: onTap,
      onMenu: onMenu,
      semanticLabel: subtitle == null ? title : '$title, $subtitle',
      builder: (context, focused) => SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: round
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: height * TvMetrics.focusScale,
              child: Center(
                // Breeze 3.1.1: only the scale moves (a transform, cheap);
                // the rim and the dimming change at once, without shadow
                // or opacity layer (the TV's chip draws every frame whole).
                child: AnimatedScale(
                  scale: focused ? TvMetrics.focusScale : 1,
                  duration: BreezeTvMotion.focus,
                  curve: OngakuMotion.curve,
                  child: Container(
                    width: width,
                    height: height,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      border: focused
                          ? Border.all(
                              color: rim,
                              width: 3,
                              strokeAlign: BorderSide.strokeAlignOutside,
                            )
                          : null,
                    ),
                    foregroundDecoration: focused
                        ? null
                        : BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            color: colorScheme.surface.withValues(alpha: 0.22),
                          ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: artwork,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // The title under the card in focus only (an Opacity of 0 or
            // 1 draws nothing or the text itself: no layer).
            Opacity(
              opacity: focused ? 1 : 0,
              child: Column(
                crossAxisAlignment: round
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: round ? TextAlign.center : TextAlign.start,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: round ? TextAlign.center : TextAlign.start,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The art of a card without a cover: a gradient with a large icon, and
/// its label written on it (collections, moods, genres, charts).
class BreezeTvTileArt extends StatelessWidget {
  const BreezeTvTileArt({
    super.key,
    required this.colors,
    this.icon,
    this.label,
    this.badge,
  });

  final List<Color> colors;
  final IconData? icon;
  final String? label;

  /// Large letters in a corner (a chart's country).
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    final badge = this.badge;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors.length > 1 ? colors : [colors.first, colors.first],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (icon != null)
            Positioned(
              right: -10,
              bottom: -10,
              child: Icon(
                icon,
                size: 80,
                color: Colors.white.withValues(alpha: 0.28),
              ),
            ),
          if (badge != null)
            Positioned(
              right: 12,
              top: 8,
              child: Text(
                badge,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: -1,
                ),
              ),
            ),
          if (label != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                // Breeze 3.1.1: no blurred text shadow (costly on a TV).
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 17,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- buttons

/// A large pill button with an icon and a label. In focus it fills with
/// the theme's colour and grows a little.
class BreezeTvButton extends StatelessWidget {
  const BreezeTvButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.autofocus = false,
    this.focusNode,
    this.expand = false,
    this.onDark = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Fills the width (rows of a list) instead of hugging its label.
  final bool expand;

  /// On an artwork's dark background (the player): light colours.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ink = onDark ? Colors.white : colorScheme.onSurface;
    return BreezeTvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: onTap,
      semanticLabel: label,
      builder: (context, focused) {
        final color = focused ? colorScheme.onPrimary : ink;
        // Breeze 3.1.1: the colour changes at once, no shadow; only the
        // scale moves.
        return AnimatedScale(
          scale: focused ? 1.05 : 1,
          duration: BreezeTvMotion.focus,
          curve: OngakuMotion.curve,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
            decoration: BoxDecoration(
              color: focused
                  ? colorScheme.primary
                  : ink.withValues(alpha: onDark ? 0.16 : 0.09),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: focused
                    ? Colors.white.withValues(alpha: 0.7)
                    : ink.withValues(alpha: 0.12),
                width: focused ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Icon(icon, size: 22, color: color),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A large round button (the player's), its label shown under it in focus.
class BreezeTvRoundButton extends StatelessWidget {
  const BreezeTvRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.size = 76,
    this.active = false,
    this.autofocus = false,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;

  /// Lit (lyrics shown, song liked).
  final bool active;

  /// Room under the button for its label.
  static const double labelHeight = 30;
  final bool autofocus;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return BreezeTvPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onTap: onTap,
      semanticLabel: label,
      builder: (context, focused) => SizedBox(
        width: size,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Breeze 3.1.1: white when in focus, no glow (no shadow on a
            // TV); only the scale moves.
            AnimatedScale(
              scale: focused ? 1.12 : 1,
              duration: BreezeTvMotion.focus,
              curve: OngakuMotion.curve,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: focused
                      ? Colors.white
                      : Colors.white.withValues(alpha: active ? 0.3 : 0.14),
                  border: Border.all(
                    color: focused
                        ? colorScheme.primary
                        : Colors.white.withValues(alpha: 0.18),
                    width: focused ? 2 : 1,
                  ),
                ),
                child: Icon(
                  icon,
                  size: size * 0.48,
                  color: focused
                      ? (active ? colorScheme.primary : Colors.black)
                      : active
                      ? colorScheme.primary
                      : Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 14),
            // The label does not widen the button: it may pass its sides.
            SizedBox(
              height: labelHeight,
              child: OverflowBox(
                maxWidth: 220,
                child: Opacity(
                  opacity: focused ? 1 : 0,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- hero

/// The top of Accueil and Explorer: a large artwork,
/// an eyebrow, a title, a subtitle and two large buttons (row 0 of the
/// page).
class BreezeTvHero extends StatelessWidget {
  const BreezeTvHero({
    super.key,
    required this.artwork,
    required this.eyebrow,
    required this.title,
    this.subtitle,
    required this.buttons,
    this.round = false,
    this.size = 168,
  });

  final Widget artwork;
  final String eyebrow;
  final String title;
  final String? subtitle;

  /// [BreezeTvButton]s, at most three (four on the pages of a playlist).
  final List<Widget> buttons;

  /// Breeze 3.1: a round artwork (an artist).
  final bool round;

  /// Breeze 3.1: side of the artwork (smaller above a list of songs).
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final size = this.size;
    final radius = round ? size / 2 : 18.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        6,
        TvMetrics.pageEnd,
        14,
      ),
      child: BreezeTvRow.custom(
        itemCount: buttons.length,
        child: Row(
          children: [
            // Breeze 3.1.1: the artwork alone, with a hairline: no blurred
            // copy of the picture behind it and no shadow, which the TV
            // drew again on every frame.
            SizedBox(
              width: size,
              height: size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(
                    color: colorScheme.onSurface.withValues(alpha: 0.08),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: artwork,
                ),
              ),
            ),
            const SizedBox(width: 32),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    eyebrow.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: TvMetrics.heroTitle,
                      height: 1.08,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 14,
                    runSpacing: 12,
                    children: [
                      for (final (index, button) in buttons.indexed)
                        BreezeTvRowItem(index: index, child: button),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A large page title (Bibliothèque, Recherche).
class BreezeTvTitle extends StatelessWidget {
  const BreezeTvTitle(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        4,
        TvMetrics.pageEnd,
        10,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 32,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// The small line at the bottom of a page that tells what the remote does.
class BreezeTvHint extends StatelessWidget {
  const BreezeTvHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TvMetrics.pageStart,
        14,
        TvMetrics.pageEnd,
        0,
      ),
      child: Row(
        children: [
          Icon(
            Icons.radio_button_checked_rounded,
            size: 16,
            color: colorScheme.onSurface.withValues(alpha: 0.45),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// On a TV, [tv]; elsewhere [child], unchanged (the hook of the pages that
/// have a TV version).
class BreezeTvSwitch extends StatelessWidget {
  const BreezeTvSwitch({super.key, required this.tv, required this.child});

  final WidgetBuilder tv;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: BreezeTv.active,
      child: child,
      builder: (context, active, child) => active ? tv(context) : child!,
    );
  }
}
