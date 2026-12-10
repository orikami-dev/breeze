// Breeze 2.5 « Modifier les infos »: the editor of one song and of a
// selection, in French, at 130 % text and on the 344 dp cover screen.
// Captures (skipped in a normal run):
//
//   flutter test test/breeze_tags_editor_test.dart \
//     --plain-name 'Breeze 2.5, tags captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/tags-shots
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/tags/tag_editor_page.dart';
import 'package:musify/ongaku/tags/tag_batch.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_filename_page.dart';
import 'package:musify/ongaku/tags/tag_patch.dart';
import 'package:musify/ongaku/tags/tag_services.dart';
import 'package:musify/ongaku/tags/tag_writer.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;

import 'breeze_tags_fixtures.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/tags-shots',
);

class _FakeServices extends TagEditorServices {
  _FakeServices(this.tags, {this.skipped = const {}, this.consent = true});

  final Map<String, TagSnapshot> tags;
  final Map<String, TagSkipReason> skipped;
  final bool consent;
  final writes = <List<TagJob>>[];
  final synced = <List<String>>[];

  @override
  Future<List<TagSnapshot?>> read(List<String> paths) async => [
    for (final p in paths) tags[p],
  ];

  @override
  Future<Map<String, TagSkipReason>> precheck(List<String> paths) async => {
    for (final p in paths)
      if (skipped[p] != null) p: skipped[p]!,
  };

  @override
  bool needsConsent(List<String> paths) => consent;

  @override
  Future<Uint8List?> pickCover() async => _shotCover ?? tinyJpeg();

  @override
  Future<Uint8List?> findCover(String artist, String title) async => null;

  @override
  Future<TagBatchResult> write(
    List<TagJob> jobs, {
    TagCancel? cancel,
    void Function(int done, int total)? onProgress,
  }) async {
    writes.add(jobs);
    return TagBatchResult(
      written: [for (final j in jobs) j.path],
      skipped: const {},
    );
  }

  @override
  Future<void> afterWrite(List<String> paths) async => synced.add(paths);
}

Map<String, Object> _song(String path, String title, String artist) => {
  'ytid': 'local_${path.hashCode}',
  'title': title,
  'artist': artist,
  'isLocal': true,
  'audioPath': path,
};

const _single = '/storage/emulated/0/Music/Gainsbourg - La Javanaise.mp3';
final _batch = [
  '/storage/emulated/0/Music/Air/01 - Air - La Femme d\'argent.mp3',
  '/storage/emulated/0/Music/Air/02 - Air - Sexy Boy.flac',
  '/storage/emulated/0/Music/Air/03 - Air - All I Need.mp3',
  '/storage/emulated/0/Music/Air/Kelly Watch the Stars.ogg',
];

_FakeServices _singleServices() => _FakeServices({
  _single: const TagSnapshot(
    title: 'La Javanaise',
    artist: 'Serge Gainsbourg',
    album: 'Gainsbourg Confidentiel',
    year: '1963',
    track: '1',
    genre: 'Chanson',
  ),
});

_FakeServices _batchServices() => _FakeServices(
  {
    _batch[0]: const TagSnapshot(
      title: "La Femme d'argent",
      artist: 'Air',
      album: 'Moon Safari',
      year: '1998',
    ),
    _batch[1]: const TagSnapshot(
      title: 'Sexy Boy',
      artist: 'Air',
      album: 'Moon Safari (Deluxe)',
      year: '1998',
    ),
    _batch[2]: const TagSnapshot(
      title: 'All I Need',
      artist: 'Air',
      album: 'Moon Safari',
      year: '1998',
    ),
  },
  skipped: {_batch[3]: TagSkipReason.format},
);

class _App extends StatelessWidget {
  const _App({super.key, required this.home, this.dark = true});

  final Widget home;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    themes.brightness = dark ? Brightness.dark : Brightness.light;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    if (_shots) {
      await _loadFonts();
      _shotCover = await _drawCover();
    }
    directory = await Directory.systemTemp.createTemp('breeze_tags_ui');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(390, 844),
    double text = 1,
    bool dark = true,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_App(key: UniqueKey(), home: page, dark: dark));
    await tester.pumpAndSettle();
  }

  testWidgets('one song: the fields of its file; only what changed is '
      'written', (tester) async {
    final services = _singleServices();
    await show(
      tester,
      TagEditorPage(
        songs: [_song(_single, 'La Javanaise', 'Serge Gainsbourg')],
        services: services,
      ),
    );
    expect(find.text('Modifier les infos'), findsOneWidget);
    for (final label in [
      'Titre',
      'Artiste',
      'Album',
      "Artiste de l'album",
      'Année',
      'Piste',
      'Genre',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Choisir une image'), findsOneWidget);
    expect(find.text('Chercher la pochette'), findsOneWidget);
    expect(find.text('Numéroter les pistes'), findsNothing);
    expect(
      find.text('Android vous demandera d’autoriser la modification.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'La Javanaise'),
      'La Javanaise (live)',
    );
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final job = services.writes.single.single;
    expect(job.path, _single);
    expect(job.edit.title, 'La Javanaise (live)');
    expect(job.edit.artist, isNull);
    expect(job.edit.album, isNull);
    expect(job.edit.cover, isNull);
    expect(services.synced.single, [_single]);
  });

  testWidgets('a batch: « Plusieurs valeurs », numbering, title from the file '
      'name, unsupported files left out', (tester) async {
    final services = _batchServices();
    await show(
      tester,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute(
          builder: (_) => TagEditorPage(
            songs: [for (final p in _batch) _song(p, p.split('/').last, 'Air')],
            services: services,
          ),
        ),
      ),
    );
    expect(find.text('4 titres'), findsOneWidget);
    // Only the shared fields.
    expect(find.text('Titre'), findsNothing);
    expect(find.text('Piste'), findsNothing);
    // The album differs: « Plusieurs valeurs »; the artist is shared.
    expect(find.widgetWithText(TextField, 'Plusieurs valeurs'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Air'), findsOneWidget);
    expect(
      find.text('Un fichier ne peut pas être modifié : il sera ignoré.'),
      findsOneWidget,
    );

    Future<void> scrollTo(Finder finder) => tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await scrollTo(find.text('Numéroter les pistes'));
    await tester.tap(find.text('Numéroter les pistes'));
    await tester.pump();
    await scrollTo(find.text('Titre depuis le nom du fichier'));
    await tester.tap(find.text('Titre depuis le nom du fichier'));
    await tester.pumpAndSettle();
    expect(find.byType(TagFilenamePage), findsOneWidget);
    await tester.tap(find.text('NN - Artiste - Titre'));
    await tester.pumpAndSettle();
    expect(find.text('Sexy Boy'), findsOneWidget);
    expect(find.textContaining('3 sur 3 correspondent'), findsOneWidget);
    await tester.tap(find.text('Appliquer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Appliqué à 3 titres'), findsOneWidget);

    await tester.dragUntilVisible(
      find.widgetWithText(TextField, 'Plusieurs valeurs'),
      find.byType(Scrollable).first,
      const Offset(0, 150),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Plusieurs valeurs'),
      'Moon Safari',
    );
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final jobs = services.writes.single;
    expect(jobs.map((j) => j.path), _batch.take(3));
    expect(jobs.map((j) => j.edit.album).toSet(), {'Moon Safari'});
    expect(jobs.map((j) => j.edit.track), ['1/3', '2/3', '3/3']);
    expect(jobs[1].edit.title, 'Sexy Boy');
    // The shared artist was not touched: not rewritten from the name.
    expect(jobs.map((j) => j.edit.artist).toSet(), {'Air'});
    expect(jobs.map((j) => j.edit.year).toSet(), {null});
  });

  testWidgets('a file that cannot be written says so and has no button', (
    tester,
  ) async {
    const path = '/storage/emulated/0/Music/a.ogg';
    await show(
      tester,
      TagEditorPage(
        songs: [_song(path, 'A', 'B')],
        services: _FakeServices(
          const {},
          skipped: {path: TagSkipReason.format},
        ),
      ),
    );
    expect(
      find.textContaining('Ce fichier ne peut pas être modifié'),
      findsOneWidget,
    );
    expect(find.textContaining('MP3 et FLAC'), findsOneWidget);
    expect(find.text('Enregistrer'), findsNothing);
  });

  for (final (name, size, text) in [
    ('130 % text', const Size(390, 844), 1.3),
    ('the 344 dp cover screen at 130 %', const Size(344, 740), 1.3),
    ('200 % text', const Size(390, 844), 2.0),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      await show(
        tester,
        TagEditorPage(
          songs: [_song(_single, 'La Javanaise', 'Serge Gainsbourg')],
          services: _singleServices(),
        ),
        size: size,
        text: text,
      );
      expect(tester.takeException(), isNull);
      await show(
        tester,
        TagEditorPage(
          songs: [for (final p in _batch) _song(p, 'x', 'Air')],
          services: _batchServices(),
        ),
        size: size,
        text: text,
      );
      expect(tester.takeException(), isNull);
      await show(
        tester,
        TagFilenamePage(paths: _batch),
        size: size,
        text: text,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Breeze 2.5, tags captures', (tester) async {
    Directory(_outDir).createSync(recursive: true);
    for (final dark in [true, false]) {
      final mode = dark ? 'dark' : 'light';
      for (final (device, size) in [
        ('phone', const Size(390, 844)),
        ('fold', const Size(884, 1104)),
      ]) {
        await show(
          tester,
          TagEditorPage(
            songs: [_song(_single, 'La Javanaise', 'Serge Gainsbourg')],
            services: _singleServices(),
          ),
          size: size,
          dark: dark,
        );
        await tester.tap(find.text('Choisir une image'));
        await tester.pumpAndSettle();
        await _capture(tester, 'editeur-$device-$mode');
        await show(
          tester,
          TagEditorPage(
            songs: [for (final p in _batch) _song(p, 'x', 'Air')],
            services: _batchServices(),
          ),
          size: size,
          dark: dark,
        );
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Switch).first, warnIfMissed: false);
        await tester.pumpAndSettle();
        await _capture(tester, 'lot-$device-$mode');
        await show(
          tester,
          TagFilenamePage(
            paths: _batch,
            initial: FilenamePatternForShots.value,
          ),
          size: size,
          dark: dark,
        );
        await _capture(tester, 'nom-fichier-$device-$mode');
      }
    }
  }, skip: !_shots);
}

/// The pattern the file name capture shows.
abstract final class FilenamePatternForShots {
  static const value = FilenamePattern.numberArtistTitle;
}

/// A cover drawn for the captures (a real image, unlike [tinyJpeg]).
Uint8List? _shotCover;

Future<Uint8List> _drawCover() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const rect = Rect.fromLTWH(0, 0, 300, 300);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1B2A6B), Color(0xFFE0457B), Color(0xFFFFC46B)],
      ).createShader(rect),
  );
  canvas.drawCircle(
    const Offset(200, 110),
    46,
    Paint()..color = const Color(0xFFFFF1C9),
  );
  final image = await recorder.endRecording().toImage(300, 300);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<void> _capture(WidgetTester tester, String name) async {
  // Images decode outside the fake clock.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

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
