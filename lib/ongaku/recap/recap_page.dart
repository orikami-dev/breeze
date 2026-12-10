/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/l10n/bibliotheque_strings.dart';
import 'package:musify/ongaku/recap/recap_cards.dart';
import 'package:musify/ongaku/recap/year_recap.dart';
import 'package:musify/ongaku/theme/ongaku_motion.dart';
import 'package:musify/services/settings_manager.dart' show wrappedEnabled;
import 'package:musify/utilities/flutter_toast.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// "Ton année en musique": full-screen cards that follow each other like
/// stories. Tap on the right (or swipe) for the next card, on the left for
/// the previous one, hold to pause. Each card can be shared as a 9:16
/// image (1080 x 1920).
class OndeaRecapPage extends StatelessWidget {
  const OndeaRecapPage({
    super.key,
    this.recap,
    this.statsEnabled,
    this.autoAdvance = const Duration(seconds: 7),
  });

  /// The recap to show; the app's statistics when null.
  final OndeaYearRecap? recap;

  /// Whether listening statistics are on; the app's setting when null.
  final bool? statsEnabled;

  /// Time on each card before the next one; null to never move alone.
  final Duration? autoAdvance;

  @override
  Widget build(BuildContext context) => _YearStories(
    recap: recap ?? OndeaYearRecap.load(),
    statsEnabled: statsEnabled,
    autoAdvance: autoAdvance,
  );
}

class _YearStories extends StatefulWidget {
  const _YearStories({
    required this.recap,
    required this.statsEnabled,
    required this.autoAdvance,
  });

  final OndeaYearRecap recap;
  final bool? statsEnabled;
  final Duration? autoAdvance;

  @override
  State<_YearStories> createState() => _YearStoriesState();
}

class _YearStoriesState extends State<_YearStories> {
  late final List<OndeaRecapCard> _cards = ondeaRecapCards(widget.recap);

  /// Only read for the "not enough listening" card.
  bool get _statsEnabled => widget.statsEnabled ?? wrappedEnabled.value;

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    final year = widget.recap.year;
    return OndeaStoryPage(
      count: _cards.length,
      autoAdvance: widget.autoAdvance,
      canShare: (i) => _cards[i] != OndeaRecapCard.notEnough,
      shareName: (i) => 'year-in-music-$year-${i + 1}.png',
      shareText: strings.recapShareText(year),
      cardBuilder: (context, i, reveal) => OndeaRecapCardView(
        card: _cards[i],
        recap: widget.recap,
        reveal: reveal,
        statsEnabled: _cards[i] != OndeaRecapCard.notEnough || _statsEnabled,
      ),
    );
  }
}

/// Builds card [index] of a story page; [reveal] runs from 0 to 1 as it
/// comes in.
typedef OndeaStoryCardBuilder = Widget Function(
  BuildContext context,
  int index,
  Animation<double> reveal,
);

/// Full-screen cards at [ondeaRecapCardSize] that follow each other like
/// stories, with Previous / Partager / Next under them (beside them on a
/// wide screen). Used by the year recap and the month recap.
class OndeaStoryPage extends StatefulWidget {
  const OndeaStoryPage({
    super.key,
    required this.count,
    required this.cardBuilder,
    required this.shareName,
    required this.shareText,
    this.canShare,
    this.autoAdvance = const Duration(seconds: 7),
  });

  final int count;
  final OndeaStoryCardBuilder cardBuilder;

  /// File name of the shared image of card i.
  final String Function(int index) shareName;

  /// Text sent with a shared card.
  final String shareText;

  /// Whether card i can be shared (all when null).
  final bool Function(int index)? canShare;

  /// Time on each card before the next one; null to never move alone.
  final Duration? autoAdvance;

  @override
  State<OndeaStoryPage> createState() => _OndeaStoryPageState();
}

class _OndeaStoryPageState extends State<OndeaStoryPage>
    with TickerProviderStateMixin {
  late final List<GlobalKey> _keys = [
    for (var i = 0; i < widget.count; i++) GlobalKey(),
  ];

  final _pages = PageController();
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final AnimationController _timer = AnimationController(
    vsync: this,
    duration: widget.autoAdvance ?? const Duration(seconds: 7),
  )..addStatusListener(_onTimer);

  var _index = 0;
  var _started = false;
  var _held = false;
  var _sharing = false;

  /// Cards move alone unless a screen reader is on (they would be cut off
  /// mid-sentence) or the page was built without it.
  bool get _auto =>
      widget.autoAdvance != null && !MediaQuery.accessibleNavigationOf(context);

  bool get _canShare => widget.canShare?.call(_index) ?? true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _startCard();
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _reveal.dispose();
    _timer.dispose();
    super.dispose();
  }

  void _startCard() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _reveal.value = 1;
    } else {
      _reveal.forward(from: 0);
    }
    _timer.value = 0;
    _resumeTimer();
  }

  void _resumeTimer() {
    if (_auto && !_held && !_sharing && _index < widget.count - 1) {
      _timer.forward();
    }
  }

  void _onTimer(AnimationStatus status) {
    if (status == AnimationStatus.completed) _go(_index + 1);
  }

  void _go(int index) {
    if (index < 0 || index >= widget.count || index == _index) return;
    if (!_pages.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: OngakuMotion.medium,
        curve: OngakuMotion.curve,
      );
    }
  }

  void _onPageChanged(int index) {
    setState(() => _index = index);
    _startCard();
  }

  void _hold(bool held) {
    _held = held;
    if (held) {
      _timer.stop();
    } else {
      _resumeTimer();
    }
  }

  void _onTapUp(TapUpDetails details, double width) {
    if (details.localPosition.dx < width / 3) {
      _go(_index - 1);
    } else {
      _go(_index + 1);
    }
  }

  Future<void> _share() async {
    if (_sharing || !_canShare) return;
    final strings = BibliothequeStrings.of(context);
    final index = _index;
    setState(() => _sharing = true);
    _timer.stop();
    // The image shows the card as it ends, not halfway through its entrance.
    _reveal.value = 1;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _keys[index].currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('Card not laid out');
      final image = await boundary.toImage(
        pixelRatio: ondeaRecapShareWidth / ondeaRecapCardSize.width,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final bytes = data?.buffer.asUint8List();
      if (bytes == null) throw StateError('Image not encoded');

      final directory = await getTemporaryDirectory();
      final name = widget.shareName(index);
      final file = File('${directory.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      final text = widget.shareText;
      final result = await SharePlus.instance.share(
        ShareParams(
          title: text,
          subject: text,
          text: text,
          files: [XFile(file.path, mimeType: 'image/png')],
          fileNameOverrides: [name],
        ),
      );
      if (result.status == ShareResultStatus.unavailable && mounted) {
        showToast(context, strings.recapShareFailed);
      }
    } catch (e, stackTrace) {
      logger.log('Recap: sharing failed', error: e, stackTrace: stackTrace);
      if (mounted) showToast(context, strings.recapShareFailed);
    } finally {
      if (mounted) {
        setState(() => _sharing = false);
        _resumeTimer();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = BibliothequeStrings.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _go(_index + 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.space): () => _hold(!_held),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            backgroundColor: Colors.black,
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth > constraints.maxHeight;
                  return Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                          child: Center(
                            child: AspectRatio(
                              aspectRatio: ondeaRecapCardSize.aspectRatio,
                              child: _frame(strings),
                            ),
                          ),
                        ),
                      ),
                      _controls(
                        strings,
                        wide ? Axis.vertical : Axis.horizontal,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _frame(BibliothequeStrings strings) {
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _onTapUp(details, constraints.maxWidth),
              onLongPressStart: (_) => _hold(true),
              onLongPressEnd: (_) => _hold(false),
              onLongPressCancel: () => _hold(false),
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.count,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, i) => FittedBox(
                  child: RepaintBoundary(
                    key: _keys[i],
                    child: widget.cardBuilder(
                      context,
                      i,
                      i == _index ? _reveal : const AlwaysStoppedAnimation(1),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 4, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _Segments(
                        count: widget.count,
                        index: _index,
                        progress: _timer,
                        timed: _auto,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: strings.recapClose,
                    visualDensity: VisualDensity.compact,
                    color: Colors.white,
                    icon: const Icon(FluentIcons.dismiss_24_regular),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BibliothequeStrings strings, Axis axis) {
    const iconColor = Colors.white;
    final previous = IconButton(
      tooltip: strings.recapPrevious,
      color: iconColor,
      disabledColor: Colors.white24,
      icon: const Icon(FluentIcons.chevron_left_24_regular),
      onPressed: _index > 0 ? () => _go(_index - 1) : null,
    );
    final next = IconButton(
      tooltip: strings.recapNext,
      color: iconColor,
      disabledColor: Colors.white24,
      icon: const Icon(FluentIcons.chevron_right_24_regular),
      onPressed: _index < widget.count - 1 ? () => _go(_index + 1) : null,
    );
    final share = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        disabledBackgroundColor: Colors.white24,
        disabledForegroundColor: Colors.white60,
      ),
      onPressed: _sharing || !_canShare ? null : _share,
      icon: _sharing
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(FluentIcons.share_24_regular, size: 20),
      label: Text(strings.recapShare),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Flex(
        direction: axis,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [previous, share, next],
      ),
    );
  }
}

/// The thin bars at the top: one per card, the current one filling up.
class _Segments extends StatelessWidget {
  const _Segments({
    required this.count,
    required this.index,
    required this.progress,
    required this.timed,
  });

  final int count;
  final int index;
  final Animation<double> progress;
  final bool timed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${index + 1} / $count',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 3,
          child: AnimatedBuilder(
            animation: progress,
            builder: (context, _) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                for (var i = 0; i < count; i++)
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: FractionallySizedBox(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: i < index
                            ? 1
                            : i > index
                            ? 0
                            : timed
                            ? progress.value
                            : 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(2),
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
    );
  }
}
