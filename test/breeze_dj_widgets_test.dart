// Breeze 3.0 « Mix DJ »: the mode in « Enchaînement » (Paramètres > Son
// and the player's panel), the queue's switch and badge, in French with
// large text on the narrow cover screen (344 dp, 130 %); and the service
// that measures two songs, decides and keeps the measures.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_dj_widgets_test.dart \
//     --plain-name 'Breeze 3.0, dj captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/dj-shots

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/dj/beat_analysis.dart';
import 'package:musify/ongaku/dj/dj_mix.dart';
import 'package:musify/ongaku/dj/dj_plan.dart';
import 'package:musify/ongaku/dj/dj_store.dart';
import 'package:musify/ongaku/dj/dj_widgets.dart';
import 'package:musify/ongaku/lecteur/player_controls.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';
import 'package:musify/ongaku/screens/ongaku_sound_page.dart';
import 'package:musify/ongaku/sound/music_bounds.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:rxdart/rxdart.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/dj-shots',
);

/// A queue in memory: three-minute songs.
class _Queue implements OndeaQueueSource {
  _Queue(List<String> ids, this.currentIndex)
    : songs = [
        for (final id in ids)
          {
            'ytid': id,
            'title': 'Titre $id',
            'artist': 'Artiste',
            'duration': 200,
            'queueEntryId': 'e$id',
          },
      ];

  final List<Map> songs;

  @override
  int currentIndex;

  @override
  Stream<List<Map>> get queue => BehaviorSubject.seeded(songs).stream;

  @override
  Stream<void> get currentChanges => const Stream.empty();

  @override
  Future<void> play(int index) async {}

  @override
  Future<void> remove(int index) async {}

  @override
  Future<void> move(String entryId, int targetIndex) async {}

  @override
  Future<void> restore(Map song, int index) async {}

  @override
  Future<void> clearUpNext() async {}

  @override
  final ValueNotifier<bool> autoplay = ValueNotifier(true);

  @override
  void setAutoplay(bool on) {}

  @override
  final ValueNotifier<bool> offline = ValueNotifier(false);

  @override
  bool isLiked(Map song) => false;

  @override
  Future<void> toggleLike(BuildContext context, Map song) async {}
}

Widget _app(Widget home, {ThemeMode mode = ThemeMode.dark}) {
  themes.themeMode = mode;
  themes.brightness = mode == ThemeMode.dark
      ? Brightness.dark
      : Brightness.light;
  final theme = getOngakuTheme(getOngakuColorScheme(null, null))
      .copyWith(platform: TargetPlatform.android);
  return RepaintBoundary(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: theme,
      darkTheme: theme,
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    ),
  );
}

/// The player's queue on its dark background.
Widget _queue(_Queue source) => Scaffold(
  backgroundColor: const Color(0xFF2B3440),
  body: SafeArea(
    child: OndeaQueueView(
      source: source,
      showRecent: false,
      artworkBuilder: (_) => const ColoredBox(color: Color(0xFF7A8696)),
    ),
  ),
);

Future<void> _cover(WidgetTester tester, Widget widget) async {
  tester.view.physicalSize = const Size(344, 760) * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(widget);
  await tester.pumpAndSettle();
}

BeatGrid _grid(double down, {int from = 0, int to = 30000}) => BeatGrid(
  bpm: 120,
  beatMs: down,
  downbeatMs: down,
  confidence: 0.9,
  fromMs: from,
  toMs: to,
);

/// A and B measured before: A's end and B's start at 120 BPM.
Future<void> _seedMeasures() async {
  await djStore(
    'A',
    BeatEdge.tail,
    DjMeasure(
      grid: _grid(170250, from: 170000, to: 200000),
      bounds: const MusicBounds(end: Duration(seconds: 198)),
    ),
  );
  await djStore(
    'B',
    BeatEdge.head,
    DjMeasure(
      grid: _grid(1200),
      bounds: const MusicBounds(start: Duration(milliseconds: 1200)),
    ),
  );
}

/// Kicks and snares at [bpm] for 30 s from [startMs], as the native
/// envelope would measure them.
BeatEnvelope _drums(double bpm, {int startMs = 0, double offset = 0.3}) {
  const rate = 8000;
  final samples = Float32List(30 * rate);
  final random = math.Random(2);
  // A steady chord under the drums, as in a song.
  for (var i = 0; i < samples.length; i++) {
    samples[i] = 0.08 * math.sin(2 * math.pi * 220 * i / rate);
  }
  var k = 0;
  for (var t = offset; t < 30; t += 60 / bpm, k++) {
    final start = (t * rate).round();
    for (var i = 0; i < rate * 0.1; i++) {
      final j = start + i;
      if (j >= samples.length) break;
      final s = i / rate;
      samples[j] += k.isEven
          ? 0.8 * math.exp(-s * 30) * math.sin(2 * math.pi * 60 * s)
          : 0.6 * math.exp(-s * 40) * (random.nextDouble() * 2 - 1);
    }
  }
  return envelopeFromPcm(samples, rate, startMs: startMs);
}

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('breeze_dj');
    Hive.init(dir.path);
    await Hive.openBox('settings');
    await Hive.openBox('cache');
    if (_shots) {
      await _loadFonts();
      await Directory(_shotsDir).create(recursive: true);
    }
  });

  setUp(() async {
    crossfadeMode.value = CrossfadeMode.auto;
    OndeaDjMix.reset();
    await Hive.box('cache').clear();
  });

  testWidgets('« Mix DJ » is a mode of Enchaînement (Paramètres > Son)', (
    tester,
  ) async {
    await _cover(
      tester,
      _app(
        const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: CrossfadeControls(),
          ),
        ),
        mode: ThemeMode.light,
      ),
    );
    expect(find.text('Mix DJ'), findsOneWidget);
    expect(find.text('Durée fixe'), findsOneWidget);
    await tester.tap(find.text('Mix DJ'));
    await tester.pumpAndSettle();
    expect(crossfadeMode.value, CrossfadeMode.dj);
    expect(Hive.box('settings').get('ongakuCrossfadeMode'), 'dj');
    expect(
      find.text('Les titres s’enchaînent sur le tempo, comme un DJ.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the player panel offers « Mix DJ » too', (tester) async {
    await _cover(
      tester,
      _app(
        Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: Builder(
              builder: (anchor) => TextButton(
                onPressed: () => showOndeaCrossfadeSheet(anchor),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mix DJ'));
    await tester.pumpAndSettle();
    expect(crossfadeMode.value, CrossfadeMode.dj);
    // The title line says it too.
    expect(find.text('Mix DJ'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the queue switch turns « Mix DJ » on and back', (tester) async {
    crossfadeMode.value = CrossfadeMode.manual;
    await _cover(tester, _app(_queue(_Queue(['A', 'B', 'C'], 0))));
    expect(find.byType(DjQueueToggle), findsOneWidget);
    await tester.tap(find.byType(DjQueueToggle));
    await tester.pumpAndSettle();
    expect(crossfadeMode.value, CrossfadeMode.dj);
    await tester.tap(find.byType(DjQueueToggle));
    await tester.pumpAndSettle();
    expect(crossfadeMode.value, CrossfadeMode.manual);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a badge between two songs mixed on the beat', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.runAsync(_seedMeasures);
    await _cover(tester, _app(_queue(_Queue(['A', 'B', 'C'], 0))));
    // Mix DJ off: no badge.
    expect(find.byType(DjMixBadge), findsNothing);
    crossfadeMode.value = CrossfadeMode.dj;
    await tester.pumpAndSettle();
    // Between A (playing) and B, not between B and C (not measured).
    expect(find.byType(DjMixBadge), findsOneWidget);
    final badge = tester.getRect(find.byType(DjMixBadge));
    final b = tester.getRect(find.text('Titre B'));
    final c = tester.getRect(find.text('Titre C'));
    expect(badge.bottom, lessThan(b.top));
    expect(badge.bottom, lessThan(c.top));
    expect(
      find.bySemanticsLabel(
        RegExp('Enchaîné sur le tempo avec le titre précédent'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  group('the service', () {
    var fetches = 0;
    setUp(() {
      fetches = 0;
      OndeaDjMix.fetchEnvelope = (source, {required tail}) async {
        fetches++;
        return source.$1.endsWith('a.m4a')
            ? _drums(124, startMs: 170000)
            : _drums(121, offset: 1.2);
      };
      OndeaDjMix.analyse = (message) async => analyseBeatsMessage(message);
    });

    const a = DjSongRef(
      id: 'A',
      title: 'Premier',
      length: Duration(seconds: 200),
    );
    const b = DjSongRef(
      id: 'B',
      title: 'Second',
      length: Duration(seconds: 210),
    );

    Future<DjDecision?> prepare(DjSongRef current, DjSongRef next) =>
        OndeaDjMix.prepare(
          current: current,
          next: next,
          currentLength: const Duration(seconds: 200),
          tailSource: () async => ('/music/a.m4a', null),
          headSource: () async => ('/music/b.m4a', null),
        );

    test('measures once, decides and keeps the measures', () async {
      crossfadeMode.value = CrossfadeMode.dj;
      final decision = await prepare(a, b);
      expect(decision!.mixes, isTrue, reason: '${decision.refusal}');
      final t = decision.transition!;
      expect(t.rate, closeTo(124 / 121, 0.01));
      expect(OndeaDjMix.matched.value, contains('A>B'));
      expect(OndeaDjMix.transitionFor('A', 'B'), same(t));
      expect(fetches, 2);
      // Kept in Hive, with the music bounds for the smart crossfade.
      expect(djStored('A', BeatEdge.tail)!.grid!.bpm, closeTo(124, 1));
      expect(djStored('B', BeatEdge.head)!.grid!.bpm, closeTo(121, 1));
      expect(
        Hive.box('cache').get('${djStoreKey('A', BeatEdge.tail)}_date'),
        isA<String>(),
      );
      expect(OndeaDjMix.headBounds('B'), isNotNull);
      expect(OndeaDjMix.tailBounds('A'), isNotNull);
      // Asked again (every position tick): nothing measured again.
      await prepare(a, b);
      OndeaDjMix.reset();
      await prepare(a, b);
      expect(fetches, 2);
    });

    test('live recordings and podcasts are never measured', () async {
      crossfadeMode.value = CrossfadeMode.dj;
      final decision = await prepare(
        a,
        const DjSongRef(id: 'L', title: 'Chanson (Live at Bercy)'),
      );
      expect(decision!.refusal, DjRefusal.excluded);
      final podcast = await prepare(
        const DjSongRef(id: 'src:podcast:42', title: 'Épisode'),
        b,
      );
      expect(podcast!.refusal, DjRefusal.excluded);
      expect(fetches, 0);
    });

    test('tempos too far apart: the smart crossfade', () async {
      crossfadeMode.value = CrossfadeMode.dj;
      OndeaDjMix.fetchEnvelope = (source, {required tail}) async =>
          source.$1.endsWith('a.m4a')
          ? _drums(128, startMs: 170000)
          : _drums(100);
      final decision = await prepare(a, b);
      expect(decision!.refusal, DjRefusal.tempo);
      expect(OndeaDjMix.transitionFor('A', 'B'), isNull);
      expect(OndeaDjMix.matched.value, isEmpty);
    });

    test('no source: tried again later, not every tick', () async {
      crossfadeMode.value = CrossfadeMode.dj;
      var asked = 0;
      Future<DjSource?> none() async {
        asked++;
        return null;
      }

      for (var i = 0; i < 3; i++) {
        final decision = await OndeaDjMix.prepare(
          current: a,
          next: b,
          currentLength: const Duration(seconds: 200),
          tailSource: none,
          headSource: none,
        );
        expect(decision!.refusal, DjRefusal.unknown);
      }
      expect(asked, 2);
    });
  });

  testWidgets('Breeze 3.0, dj captures', (tester) async {
    await tester.runAsync(_seedMeasures);
    for (final (device, size) in const [
      ('cover', Size(344, 760)),
      ('phone', Size(390, 844)),
      ('fold', Size(673, 841)),
    ]) {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      crossfadeMode.value = CrossfadeMode.dj;
      await tester.pumpWidget(_app(_queue(_Queue(['A', 'B', 'C', 'D'], 0))));
      await tester.pumpAndSettle();
      await _capture(tester, 'queue-$device');
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          _app(
            Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enchaînement',
                        style: TextStyle(
                          fontSize: 16,
                          color: mode == ThemeMode.dark ? Colors.white : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const CrossfadeControls(),
                    ],
                  ),
                ),
              ),
            ),
            mode: mode,
          ),
        );
        await tester.pumpAndSettle();
        await _capture(tester, 'setting-$device-${mode.name}');
      }
      await tester.pumpWidget(
        _app(
          Scaffold(
            backgroundColor: const Color(0xFF2B3440),
            body: Center(
              child: Builder(
                builder: (anchor) => TextButton(
                  onPressed: () => showOndeaCrossfadeSheet(anchor),
                  child: const Text('Enchaînement'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enchaînement'));
      await tester.pumpAndSettle();
      await _capture(tester, 'panel-$device');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  }, skip: !_shots);
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_shotsDir/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
}

/// Loads every font of the app (Inter, icons) so the captures use them.
Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  for (final font in manifest as List) {
    final loader = FontLoader(font['family'] as String);
    for (final asset in font['fonts'] as List) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
}
