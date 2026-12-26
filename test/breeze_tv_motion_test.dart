// Breeze 3.1.1, lot fluidité: one light switch for a TV (BreezeTvMotion).
// On a TV a page comes in without a slide or a cross-fade (the page left
// is no longer drawn from the first frame, the new one clears from a veil
// of the background colour in 120 ms) and Back is a cut; the glass has no
// blur and no shadow; pictures are decoded at the size they are shown; the
// safe area of a TV is 5 % on each side. A phone keeps the iOS slide. The
// launcher entry (icon or card) follows the theme.

import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;
import 'package:flutter/rendering.dart' show RenderOffstage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_motion.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/theme/app_themes.dart' as themes;

void main() {
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_tv_motion');
    Hive.init(directory.path);
    await Hive.openBox('settings');
    themes.brightness = Brightness.dark;
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  tearDown(() => BreezeTv.debugSet(false));

  group('decode size', () {
    test('a square or tall box: its height in pixels, rounded up to 64', () {
      expect(breezeTvDecodeSize(124, 124, 2), (width: null, height: 256));
      expect(breezeTvDecodeSize(100, 150, 2), (width: null, height: 320));
      expect(breezeTvDecodeSize(10, 10, 1), (width: null, height: 64));
    });

    test('a wide box: its width; an unbounded side is left out', () {
      expect(breezeTvDecodeSize(196, 110, 2), (width: 448, height: null));
      expect(breezeTvDecodeSize(double.infinity, 124, 2), (
        width: null,
        height: 256,
      ));
      expect(breezeTvDecodeSize(124, double.infinity, 2), (
        width: 256,
        height: null,
      ));
      expect(breezeTvDecodeSize(double.infinity, double.infinity, 2), isNull);
    });
  });

  test('the safe area of a TV: 5 % on each side', () {
    expect(
      BreezeTvLayer.safeInsets(const Size(960, 540)),
      const EdgeInsets.fromLTRB(48, 27, 48, 27),
    );
    expect(
      BreezeTvLayer.safeInsets(const Size(1920, 1080)),
      const EdgeInsets.fromLTRB(96, 54, 96, 54),
    );
  });

  testWidgets('the launcher entry follows the theme when the app is hidden, '
      'and the music goes on', (tester) async {
    const channel = MethodChannel('ongaku_sound');
    final calls = <String>[];
    var changed = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'setOpeningMode') return true;
      final palette = (call.arguments as Map?)?['palette'];
      calls.add([call.method, ?palette].join(' '));
      return changed;
    });
    final mode = themes.themeMode;
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
      ongakuPalette.value = OngakuPalette.base;
      themes.themeMode = mode;
    });
    Future<void> hide() async {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
    }

    Future<void> show() async {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    ongakuWatchPaletteIcon();
    themes.themeMode = ThemeMode.dark;
    ongakuPalette.value = OngakuPalette.ai;
    await tester.pump();
    // Never in front: Android closes the task of an entry that goes away.
    expect(calls, isEmpty);
    await hide();
    expect(calls, ['setLauncherIcon ai']);
    // The task goes with the old entry: nobody closed the app. Once only.
    expect(ondeaTaskClosedByIcon(), isTrue);
    expect(ondeaTaskClosedByIcon(), isFalse);

    // Back at once: the entry the app was started from stays for now.
    calls.clear();
    await show();
    expect(calls, isEmpty);
    await hide();
    await show();
    expect(calls, ['setLauncherIcon ai', 'keepLauncherIcon']);
    expect(ondeaTaskClosedByIcon(), isFalse);

    // Nothing changed: closing the app stops the music, as before.
    changed = false;
    calls.clear();
    await hide();
    expect(calls, ['setLauncherIcon ai']);
    expect(ondeaTaskClosedByIcon(), isFalse);
    // Behind a clip in Cirrus: the entry stays, or Android would close the
    // task the clip's Back leads to. The next time, as usual.
    await show();
    calls.clear();
    ondeaBehindClip = true;
    await hide();
    expect(calls, isEmpty);
    await show();
    expect(ondeaBehindClip, isFalse);
    await hide();
    expect(calls, ['setLauncherIcon ai']);
    // And long after a change too.
    changed = true;
    await show();
    await hide();
    expect(
      ondeaTaskClosedByIcon(DateTime.now().add(const Duration(minutes: 1))),
      isFalse,
    );
    await show();
  });

  test('a TV keeps a small image cache', () {
    final cache = PaintingBinding.instance.imageCache;
    final bytes = cache.maximumSizeBytes;
    final count = cache.maximumSize;
    addTearDown(() {
      cache
        ..maximumSizeBytes = bytes
        ..maximumSize = count;
    });
    BreezeTvMotion.applyImageBudget();
    expect(cache.maximumSizeBytes, 48 << 20);
    expect(cache.maximumSize, 160);
  });

  bool offstage(WidgetTester tester, String text) {
    final finder = find.text(text, skipOffstage: false);
    if (finder.evaluate().isEmpty) return true;
    var hidden = false;
    RenderObject? ancestor = tester.renderObject(finder);
    while (ancestor != null) {
      if (ancestor is RenderOffstage && ancestor.offstage) hidden = true;
      ancestor = ancestor.parent;
    }
    return hidden;
  }

  Future<NavigatorState> app(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: getOngakuTheme(getOngakuColorScheme(null, null)),
        home: const Scaffold(body: Text('first')),
      ),
    );
    return tester.state<NavigatorState>(find.byType(Navigator));
  }

  for (final (name, route) in <(String, Route<void> Function())>[
    ('BreezePageRoute', () => BreezePageRoute<void>(builder: (_) => _second)),
    (
      'the theme (MaterialPageRoute)',
      () => MaterialPageRoute(builder: (_) => _second),
    ),
  ]) {
    testWidgets('TV, $name: the page left is not drawn from the first frame, '
        'the new one comes in 120 ms, Back is a cut', (tester) async {
      BreezeTv.debugSet(true);
      final navigator = await app(tester);
      final page = route() as PageRoute<void>;
      unawaited(navigator.push(page));
      expect(page.transitionDuration, BreezeTvMotion.pageIn);
      expect(page.reverseTransitionDuration, Duration.zero);
      await tester.pump();
      expect(offstage(tester, 'first'), isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      // No cross-fade: the first page is gone, the second is whole (no
      // slide: at its place from the first frame).
      expect(offstage(tester, 'first'), isTrue);
      expect(offstage(tester, 'second'), isFalse);
      expect(tester.getTopLeft(find.text('second')).dx, 0);
      expect(
        find.descendant(
          of: find.byType(Navigator),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(milliseconds: 130));
      expect(page.animation!.isCompleted, isTrue);
      // Back: the second page is gone on the next frame.
      navigator.pop();
      await tester.pump();
      await tester.pump();
      expect(find.text('second', skipOffstage: false), findsNothing);
      expect(offstage(tester, 'first'), isFalse);
    });
  }

  testWidgets('TV: a page of another kind over an iOS page hides it too', (
    tester,
  ) async {
    BreezeTv.debugSet(true);
    final navigator = await app(tester);
    unawaited(navigator.push(BreezePageRoute<void>(builder: (_) => _second)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    unawaited(
      navigator.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const Scaffold(body: Text('third')),
        ),
      ),
    );
    await tester.pump();
    expect(offstage(tester, 'second'), isTrue);
    await tester.pump(const Duration(milliseconds: 400));
    navigator.pop();
    await tester.pumpAndSettle();
    expect(offstage(tester, 'second'), isFalse);
  });

  testWidgets('a phone keeps the iOS slide: both pages drawn while it '
      'slides', (tester) async {
    final navigator = await app(tester);
    final page = BreezePageRoute<void>(builder: (_) => _second);
    expect(
      page.transitionDuration,
      CupertinoPageRoute<void>(builder: (_) => _second).transitionDuration,
    );
    expect(page.reverseTransitionDuration, isNot(Duration.zero));
    unawaited(navigator.push(page));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(offstage(tester, 'first'), isFalse);
    expect(tester.getTopLeft(find.text('second')).dx, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('the glass: no blur and no shadow on a TV', (tester) async {
    Future<void> glass() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: getOngakuTheme(getOngakuColorScheme(null, null)),
          home: const Scaffold(
            body: Center(
              child: GlassSurface(child: SizedBox(width: 80, height: 40)),
            ),
          ),
        ),
      );
    }

    await glass();
    final phone = tester.widgetList<BackdropFilter>(
      find.byType(BackdropFilter),
    );
    expect(phone.any((filter) => filter.enabled), isTrue);

    BreezeTv.debugSet(true);
    await glass();
    expect(BreezeTvMotion.blur, isFalse);
    expect(BreezeTvMotion.shadows, isFalse);
    final tv = tester.widgetList<BackdropFilter>(find.byType(BackdropFilter));
    expect(tv.any((filter) => filter.enabled), isFalse);
  });
}

const _second = Scaffold(
  body: Align(alignment: Alignment.topLeft, child: Text('second')),
);
