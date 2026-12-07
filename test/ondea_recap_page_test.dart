import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/recap/recap_banner.dart';
import 'package:musify/ongaku/recap/recap_cards.dart';
import 'package:musify/ongaku/recap/recap_page.dart';
import 'package:musify/ongaku/recap/year_recap.dart';

Map<String, dynamic> _song(String id, String artist, int seconds, String at) =>
    {
      'ytid': id,
      'title': 'Song $id',
      'artist': artist,
      'image': '',
      'seconds': seconds,
      'playCount': 4,
      'lastPlayed': at,
    };

OndeaYearRecap _fullRecap() => OndeaYearRecap.fromMonths(2026, {
  '2026-03': {
    'totalSeconds': 5 * 3600,
    'songs': {
      'a': _song('a', 'Artist X', 4000, '2026-03-14T21:10:00'),
      'b': _song('b', 'Artist Y', 2000, '2026-03-14T20:30:00'),
    },
  },
  '2026-04': {
    'totalSeconds': 2 * 3600,
    'songs': {'c': _song('c', 'Artist Z', 1000, '2026-04-02T08:00:00')},
  },
}, now: DateTime(2026, 12, 7));

OndeaYearRecap _emptyRecap() =>
    OndeaYearRecap.fromMonths(2026, const {}, now: DateTime(2026, 12, 7));

Widget _app(Widget child, {double textScale = 1}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child,
    ),
  ),
);

void main() {
  testWidgets('cards follow each other with taps and buttons', (tester) async {
    await tester.pumpWidget(
      _app(OndeaRecapPage(recap: _fullRecap(), autoAdvance: null)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your 2026 in Music'), findsOneWidget);
    expect(find.text('Since 1 January'), findsOneWidget);

    // Right part of the card: next.
    final frame = tester.getRect(find.byType(PageView));
    await tester.tapAt(Offset(frame.right - 20, frame.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('MINUTES LISTENED'), findsOneWidget);
    expect(find.text('420'), findsOneWidget);
    expect(find.text("That's 7 hours of music."), findsOneWidget);
    expect(find.text('Your top month: March'), findsOneWidget);

    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('YOUR #1 SONG'), findsOneWidget);
    expect(find.text('Song a'), findsOneWidget);

    // Left part of the card: previous.
    await tester.tapAt(Offset(frame.left + 20, frame.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('MINUTES LISTENED'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous'));
    await tester.pumpAndSettle();
    expect(find.text('Your 2026 in Music'), findsOneWidget);
    final previous = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('Previous'),
        matching: find.byType(IconButton),
      ),
    );
    expect(previous.onPressed, isNull, reason: 'first card');
  });

  testWidgets('cards move on alone, and not with a screen reader', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        OndeaRecapPage(
          recap: _fullRecap(),
          autoAdvance: const Duration(seconds: 2),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Your 2026 in Music'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('MINUTES LISTENED'), findsOneWidget);

    // Holding the card pauses it.
    final frame = tester.getCenter(find.byType(PageView));
    final hold = await tester.startGesture(frame);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('MINUTES LISTENED'), findsOneWidget);
    await hold.up();

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(
        OndeaRecapPage(
          recap: _fullRecap(),
          autoAdvance: const Duration(seconds: 2),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Your 2026 in Music'), findsOneWidget);
  });

  testWidgets('little data: one card, nothing to share', (tester) async {
    await tester.pumpWidget(
      _app(OndeaRecapPage(recap: _emptyRecap(), statsEnabled: true)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not enough listening yet'), findsOneWidget);
    expect(find.textContaining('your 2026 recap fills up'), findsOneWidget);
    final share = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Share'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(share.onPressed, isNull);

    await tester.pumpWidget(
      _app(OndeaRecapPage(recap: _emptyRecap(), statsEnabled: false)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Listening statistics are off'), findsOneWidget);
  });

  testWidgets('every card fits, with large text and in landscape', (
    tester,
  ) async {
    final recap = _fullRecap();
    for (final card in [...ondeaRecapCards(recap), OndeaRecapCard.notEnough]) {
      await tester.pumpWidget(
        _app(
          Center(
            child: OndeaRecapCardView(card: card, recap: recap),
          ),
          textScale: 2,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: card.name);
    }

    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(OndeaRecapPage(recap: recap, autoAdvance: null), textScale: 1.5),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Next'), findsOneWidget);
  });

  group('banner', () {
    late Directory root;
    setUpAll(() async {
      root = await Directory.systemTemp.createTemp('ondea_recap_banner');
      Hive.init(root.path);
      await Hive.openBox('settings');
    });
    tearDownAll(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    testWidgets('home banner: December and January only, with listening', (
      tester,
    ) async {
      Future<void> pump(DateTime now, OndeaYearRecap recap) async {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: OndeaRecapBanner(now: now, recap: recap),
            ),
          ),
        );
      }

      await pump(DateTime(2026, 12, 7), _fullRecap());
      expect(find.text('Your 2026'), findsOneWidget);
      expect(find.text('420 min'), findsOneWidget);

      await pump(DateTime(2026, 6, 7), _fullRecap());
      expect(find.text('Your 2026'), findsNothing);

      await pump(DateTime(2026, 12, 7), _emptyRecap());
      expect(find.text('Your 2026'), findsNothing);
    });

    testWidgets('statistics page: always there', (tester) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: OndeaRecapBanner.stats(
              now: DateTime(2026, 6, 7),
              recap: _emptyRecap(),
            ),
          ),
          textScale: 2,
        ),
      );
      expect(find.text('Your Year in Music'), findsOneWidget);
      expect(find.text('Your 2026 recap, card by card'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
