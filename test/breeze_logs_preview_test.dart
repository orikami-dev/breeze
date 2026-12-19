// Breeze 3.1 « réseau »: the logs are shown, exactly as sent and already
// scrubbed, before they leave the phone.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_logs_preview_test.dart \
//     --plain-name 'logs preview captures' \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/reseau-shots

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/l10n/reseau_strings.dart';
import 'package:musify/ongaku/reseau/logs_preview.dart';
import 'package:musify/ongaku/services/ongaku_logs.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/reseau-shots',
);

/// A report as the logs page builds it: scrubbed, long.
String _report({int extra = 3000}) {
  final journal = StringBuffer()
    ..writeln('[2026-12-19 10:00:00] start')
    ..writeln('[2026-12-19 10:00:02] play dQw4w9WgXcQ')
    ..writeln('[2026-12-19 10:00:03] mail jane.doe@example.com')
    ..writeln('[2026-12-19 10:00:04] could not reach musique.maison.example')
    ..writeln('[2026-12-19 10:00:05] login jeanne ok — été « ok »');
  for (var i = 0; i < extra; i++) {
    journal.writeln('[2026-12-19 10:01:00] player: buffering $i');
  }
  journal.write('[2026-12-19 11:00:00] the last line');
  return buildOngakuReport(
    header: const {'App': 'Breeze 3.1.0 (3100)', 'Android': '15 (API 35)'},
    sound: const {'Sortie': 'speaker'},
    journal: journal.toString(),
    scrubber: OngakuScrubber(
      servers: const ['musique.maison.example'],
      accounts: const ['jeanne'],
    ),
  );
}

Widget _app({
  required String payload,
  required List<String> sent,
  ValueChanged<bool>? done,
  double textScale = 1,
  ThemeMode mode = ThemeMode.light,
}) {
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () async {
                final ok = await breezeSendLogsAfterPreview(
                  context,
                  payload,
                  (content) async => sent.add(content),
                );
                done?.call(ok);
              },
              child: const Text('Exporter'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_logs_preview');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    if (_shots) {
      await _loadFonts();
      await Directory(_shotsDir).create(recursive: true);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('the preview lines give back the report, byte for byte', () {
    final payload = '${_report(extra: 10)}\n';
    final preview = BreezeLogsPreview(payload: payload);
    expect(preview.lines.join('\n'), payload);
    expect(utf8.encode(preview.lines.join('\n')), utf8.encode(payload));
    expect(preview.bytes, utf8.encode(payload).length);
  });

  testWidgets('« Envoyer » sends exactly the text shown, already scrubbed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final payload = _report();
    final sent = <String>[];
    bool? result;
    await tester.pumpWidget(
      _app(payload: payload, sent: sent, done: (ok) => result = ok),
    );
    await tester.tap(find.text('Exporter'));
    await tester.pumpAndSettle();

    final strings = ReseauStrings.forLanguage('fr');
    expect(find.text(strings.logsPreviewTitle), findsOneWidget);
    expect(find.text(strings.logsPreviewHidden), findsOneWidget);
    final lines = payload.split('\n');
    expect(
      find.text(
        strings.logsPreviewSize(lines.length, utf8.encode(payload).length),
      ),
      findsOneWidget,
    );
    // Scrubbed: what is personal is not on screen, nor in what is sent.
    expect(find.textContaining('<email>'), findsOneWidget);
    expect(find.textContaining('jane.doe'), findsNothing);
    expect(payload, isNot(contains('musique.maison.example')));
    expect(payload, isNot(contains('jeanne')));
    // Long logs: only the lines on screen are built.
    expect(find.text(lines.first), findsOneWidget);
    expect(find.text('[2026-12-19 11:00:00] the last line'), findsNothing);
    final preview = tester.widget<BreezeLogsPreview>(
      find.byType(BreezeLogsPreview),
    );
    expect(preview.lines.join('\n'), payload);
    expect(sent, isEmpty);

    await tester.tap(find.byKey(const ValueKey('breeze-logs-preview-send')));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(identical(sent.single, payload), isTrue);
    expect(result, isTrue);
  });

  testWidgets('« Annuler » sends nothing', (tester) async {
    final sent = <String>[];
    bool? result;
    await tester.pumpWidget(
      _app(payload: _report(extra: 5), sent: sent, done: (ok) => result = ok),
    );
    await tester.tap(find.text('Exporter'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('breeze-logs-preview-cancel')));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(result, isFalse);
    expect(find.byType(BreezeLogsPreview), findsNothing);
  });

  for (final (name, size) in const [
    ('cover', Size(344, 760)),
    ('fold', Size(673, 841)),
  ]) {
    for (final scale in const [1.3, 2.0]) {
      testWidgets('fits the $name screen at ${(scale * 100).round()} %', (
        tester,
      ) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(payload: _report(extra: 40), sent: [], textScale: scale),
        );
        await tester.tap(find.text('Exporter'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('breeze-logs-preview-send')).hitTestable(),
          findsOneWidget,
        );
      });
    }
  }

  testWidgets('logs preview captures', (tester) async {
    for (final (device, size, scale) in const [
      ('cover', Size(344, 760), 1.0),
      ('cover-200', Size(344, 760), 2.0),
      ('phone', Size(390, 844), 1.0),
      ('fold', Size(673, 841), 1.0),
    ]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(
            payload: _report(extra: 200),
            sent: [],
            mode: mode,
            textScale: scale,
          ),
        );
        await tester.tap(find.text('Exporter'));
        await tester.pumpAndSettle();
        await _capture(tester, 'logs-preview-$device-${mode.name}');
        await tester.pumpWidget(const SizedBox.shrink());
      }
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
