import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/l10n/stockage_strings.dart';
import 'package:musify/ongaku/storage/artwork/ondea_artwork.dart';
import 'package:musify/ongaku/storage/storage_breakdown.dart';
import 'package:musify/ongaku/storage/storage_page.dart';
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

void main() {
  late Directory root;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('ondea_storage_page');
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
    // Hive stays open: writes started inside the tests' fake time never end.
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Left for the system to clean.
    }
  });

  testWidgets('the page shows each category and its Vider button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2600) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Some downloads and some artwork cache, measured for real.
    await tester.runAsync(() async {
      final tracks = Directory('$applicationDirPath/${FilePaths.tracksDir}')
        ..createSync(recursive: true);
      File('${tracks.path}/a.m4a').writeAsBytesSync(List.filled(3000, 1));
      final images = Directory('${root.path}/tmp/libCachedImageData')
        ..createSync(recursive: true);
      File('${images.path}/b.jpg').writeAsBytesSync(List.filled(1000, 1));
      await OndeaStorage.instance.refresh();
    });
    final measured = OndeaStorage.instance.breakdown.value!;
    expect(measured[StorageCategory.downloads], 3000);
    expect(measured[StorageCategory.artwork], 1000);

    await tester.pumpWidget(_app(const OndeaStoragePage()));
    await tester.pump(const Duration(seconds: 1));

    final strings = StockageStrings.forLanguage('fr');
    for (final category in StorageCategory.values) {
      expect(find.text(strings.category(category)), findsOneWidget);
    }
    expect(find.text(strings.clear), findsNWidgets(5));
    expect(find.byType(StorageBar), findsOneWidget);
    // Breeze 2.3: « Économiser les données » is in Settings > Son.
    expect(find.text(strings.dataSaver), findsNothing);
    expect(find.text(strings.qualityDownload), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Nothing in the listening cache: its button is off.
    final buttons = find.ancestor(
      of: find.text(strings.clear),
      matching: find.byType(TextButton),
    );
    expect(tester.widget<TextButton>(buttons.at(0)).onPressed, isNull);

    // One confirmation before emptying; cancelling keeps the files.
    await tester.tap(buttons.at(1));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.text(strings.clearQuestion(StorageCategory.downloads)),
      findsOneWidget,
    );
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      File('$applicationDirPath/${FilePaths.tracksDir}/a.m4a').existsSync(),
      isTrue,
    );
  });

  testWidgets('choosing a maximum cache size stores it', (tester) async {
    tester.view.physicalSize = const Size(390, 2600) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const OndeaStoragePage(), language: 'en'));
    await tester.pump(const Duration(seconds: 1));
    final strings = StockageStrings.forLanguage('en');
    await tester.tap(find.text(strings.cacheMax));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.size(5000000000)).last);
    await tester.pumpAndSettle();
    expect(ondeaCacheMaxBytes.value, 5000000000);
    expect(Hive.box('settings').get('ondeaCacheMaxBytes'), 5000000000);
  });

  testWidgets('a playlist without picture gets a mosaic or a gradient', (
    tester,
  ) async {
    Map song(String id) => {
      'ytid': id,
      'image': 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
    };
    final four = {
      'title': 'Road trip',
      'list': [
        song('aaaaaaaaaaa'),
        song('aaaaaaaaaaa'),
        song('bbbbbbbbbbb'),
        song('ccccccccccc'),
        song('ddddddddddd'),
      ],
    };
    expect(OndeaPlaylistCover.mosaicUrls(four), hasLength(4));
    final two = {
      'title': 'Road trip',
      'list': [song('aaaaaaaaaaa'), song('bbbbbbbbbbb')],
    };
    expect(OndeaPlaylistCover.mosaicUrls(two), hasLength(2));
    expect(
      OndeaGradientCover.colorsFor('Road trip'),
      OndeaGradientCover.colorsFor(' road TRIP '),
    );

    await tester.pumpWidget(
      _app(Center(child: OndeaPlaylistCover(playlist: two, size: 160))),
    );
    expect(find.byType(OndeaGradientCover), findsOneWidget);
    expect(find.text('Road trip'), findsOneWidget);
  });
}
