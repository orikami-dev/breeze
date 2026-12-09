import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/l10n/optimiser_strings.dart';
import 'package:musify/ongaku/l10n/stockage_strings.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';
import 'package:musify/ongaku/storage/optimiser/optimiser_section.dart';
import 'package:musify/ongaku/storage/storage_page.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/io_service.dart';

Widget _app(Widget home, {String language = 'fr'}) => MaterialApp(
  locale: Locale(language),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

DownloadEntry _song(String id, int mb, {String title = 'Titre'}) =>
    DownloadEntry(
      id: id,
      bytes: mb * 1000 * 1000,
      downloadedAt: DateTime(2025),
      title: title,
      artist: 'Artiste',
    );

void main() {
  late Directory root;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('ondea_optimiser_page');
    applicationDirPath = '${root.path}/app';
    Directory(applicationDirPath).createSync(recursive: true);
    Hive.init(root.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    final temporary = Directory('${root.path}/tmp')..createSync();
    OndeaStorage.instance.useTemporaryDirectory(temporary);
  });

  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Left for the system to clean.
    }
  });

  testWidgets('the Stockage page has the Optimiser group and Économe', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 3200) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(const OndeaStoragePage()));
    await tester.pump(const Duration(seconds: 1));

    final strings = OptimiserStrings.forLanguage('fr');
    for (final title in [
      strings.freeUp,
      strings.lighten,
      strings.cap,
      strings.cleanup,
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text(strings.off), findsOneWidget);
    expect(find.text(strings.cleanupOff), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The download quality offers « Économe » with its size per hour.
    final stockage = StockageStrings.forLanguage('fr');
    await tester.tap(find.text(stockage.qualityDownload));
    await tester.pumpAndSettle();
    final economy =
        '${strings.economy} · ${qualityPerHour(strings, economyQuality)}';
    expect(find.text(economy), findsOneWidget);
    expect(economy, contains('Mo/h'));
    await tester.tap(find.text(economy));
    await tester.pumpAndSettle();
    expect(ondeaDownloadQuality.value, economyQuality);
    expect(Hive.box('settings').get('ondeaDownloadQuality'), economyQuality);
    ondeaDownloadQuality.value = null;
  });

  testWidgets('Libérer de la place: nothing goes before the button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final strings = OptimiserStrings.forLanguage('fr');
    final groups = freeSpaceGroups(
      strings,
      plan: FreeSpacePlan(
        duplicates: [_song('a', 4, title: 'Copie')],
        neverPlayed: [_song('b', 6), _song('c', 5)],
        stale: [_song('d', 10)],
      ),
      listenCacheBytes: 100 * 1000 * 1000,
      artworkBytes: 0,
    );
    expect(groups.map((g) => g.kind), [
      FreeSpaceKind.duplicates,
      FreeSpaceKind.neverPlayed,
      FreeSpaceKind.stale,
      FreeSpaceKind.listenCache,
    ]);

    List<FreeSpaceGroup>? freed;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: FreeSpaceSheet(
              groups: groups,
              onFree: (chosen) => freed = chosen,
            ),
          ),
        ),
      ),
    );

    // Old songs are not ticked at first: 4 + 11 + 100 Mo.
    expect(find.text(strings.freeButton(115 * 1000 * 1000)), findsOneWidget);
    expect(
      find.text('${strings.songs(2)} · ${strings.size(11000000)}'),
      findsOneWidget,
    );
    expect(freed, isNull);

    // Untick the listening cache, tick the old songs.
    await tester.tap(find.text(strings.listenCache));
    await tester.pump();
    await tester.tap(find.text(strings.notPlayed3Months));
    await tester.pump();
    expect(find.text(strings.freeButton(25 * 1000 * 1000)), findsOneWidget);

    // The songs of a group show on demand.
    expect(find.textContaining('Copie'), findsNothing);
    await tester.tap(find.byIcon(Icons.expand_more_rounded).first);
    await tester.pump();
    expect(find.textContaining('Copie'), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    expect(freed!.map((g) => g.kind), [
      FreeSpaceKind.duplicates,
      FreeSpaceKind.neverPlayed,
      FreeSpaceKind.stale,
    ]);
  });

  testWidgets('a limit that removes songs at once shows them first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var confirmed = 0;
    var cancelled = 0;
    final songs = [for (var i = 0; i < 45; i++) _song('s$i', 1)];
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: RemovalPreview(
              songs: songs,
              onConfirm: () => confirmed++,
              onCancel: () => cancelled++,
            ),
          ),
        ),
      ),
    );
    final strings = OptimiserStrings.forLanguage('fr');
    expect(find.text(strings.removeTitle(45, 45000000)), findsOneWidget);
    expect(find.text(strings.andMore(5)), findsOneWidget);
    await tester.tap(find.text(strings.cancel));
    await tester.tap(find.text(strings.removeAndTurnOn));
    expect((confirmed, cancelled), (1, 1));
  });
}
