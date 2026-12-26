// Breeze 3.1.1, lot « reglages »: Paramètres on a TV, with the remote only
// (arrows, OK, Back) at 960 x 540 (a 1080p TV at density 2).
//
// * The settings a TV hides (one list, tv_hidden_settings.dart): absent
//   from every category, their empty groups and categories gone, phones
//   unchanged.
// * Every row of every category takes the remote and does something with
//   OK (a switch turns, a page or a sheet opens and Back comes back to the
//   same row), with no focus lost or trapped on the way.
// * Thème: OK unfolds the theme cards with the remote on the theme in
//   use, Left / Right go from card to card, OK applies one; « Clair ou
//   sombre »: the sheet takes the remote and gives it back.
// * Enchaînement's slider: Left / Right change the value, Back leaves.
// * The equalizer's bands: OK takes one, Up / Down move it.
//
// Captures (look at them):
//   flutter test test/breeze_tv_settings_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/reglages
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart'
    show ondeaSettingsSelection;
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/sound/equalizer_availability.dart';
import 'package:musify/ongaku/sound/equalizer_page.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_layer_row.dart';
import 'package:musify/ongaku/sound/sound_math.dart' show SoundLayer;
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/tv/tv_capabilities.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_hidden_settings.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/ongaku/tv/tv_settings.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/io_service.dart' show applicationDirPath;
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/reglages-shots',
);

/// Hidden on every TV (the lead can adjust the list; this keeps it in
/// sight).
const _alwaysHidden = {
  'androidAuto',
  'routines',
  'doubleTapLike',
  'shakeToSkip',
  'floatingLyrics',
  'lockScreenLyrics',
  'reveil',
  'calibratedSound',
  'audioDevices',
  'qualityMobile',
  'dataSaver',
  'clipVideos',
  'animatedArtwork',
  'widgets',
  'notifySorties',
  'travel',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_tv_settings');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    applicationDirPath = directory.path;
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    OndeaVoiceSearch.debugAvailable = false;
    BreezeTvTransport.instance = _Transport();
    if (_shots) {
      await _loadFonts();
      // Captures for Orikami: no « DEBUG » ribbon.
      WidgetsApp.debugAllowBannerOverride = false;
    }
  });

  tearDownAll(() async {
    BreezeTv.debugSet(false);
    BreezeTvCapabilities.debugSet();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    // The real app closes Hive when it goes (end of a test).
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
    }
    shouldWeCheckUpdates.value = false;
    BreezeTv.debugSet(true);
    // The links would open a browser (none in tests).
    BreezeTvCapabilities.debugSet(browser: false);
    breezeEqualizerAvailable.value = true;
    OngakuSoundEngine.supported.value = true;
    offlineMode.value = false;
    ondeaHomeFeedSource = _NoConnection();
    ondeaSettingsSelection.value = null;
  });

  group('the hidden settings', () {
    test('one list, the same on every TV', () {
      expect(breezeTvHiddenSettings, _alwaysHidden);
    });

    test('a phone hides nothing', () {
      BreezeTv.debugSet(false);
      BreezeTvCapabilities.debugSet(
        documents: false,
        folders: false,
        browser: false,
        share: false,
      );
      breezeEqualizerAvailable.value = false;
      for (final id in [
        ..._alwaysHidden,
        'equalizer',
        'backupPage',
        'sourceCode',
      ]) {
        expect(breezeSettingHiddenOnTv(id), isFalse, reason: id);
      }
    });

    test('a TV hides what it cannot open', () {
      BreezeTvCapabilities.debugSet();
      for (final id in [
        'equalizer',
        'backupPage',
        'backupExport',
        'backupShare',
        'backupImport',
        'autoBackup',
        'syncCloud',
        'sourceCode',
        'allReleases',
        'reportIssue',
      ]) {
        expect(breezeSettingHiddenOnTv(id), isFalse, reason: id);
      }
      breezeEqualizerAvailable.value = false;
      expect(breezeSettingHiddenOnTv('equalizer'), isTrue);
      BreezeTvCapabilities.debugSet(documents: false, browser: false);
      expect(breezeSettingHiddenOnTv('backupExport'), isTrue);
      expect(breezeSettingHiddenOnTv('backupImport'), isTrue);
      expect(breezeSettingHiddenOnTv('backupShare'), isFalse);
      expect(breezeSettingHiddenOnTv('backupPage'), isFalse);
      expect(breezeSettingHiddenOnTv('reportIssue'), isTrue);
      BreezeTvCapabilities.debugSet(
        documents: false,
        folders: false,
        share: false,
      );
      expect(breezeSettingHiddenOnTv('backupPage'), isTrue);
      expect(breezeSettingHiddenOnTv('syncCloud'), isTrue);
    });

    test('a category hides its hidden rows, their group and search hits', () {
      final section = OndeaSettingsSection(
        title: 'Lecture',
        id: 'playback',
        tint: Colors.red,
        items: [
          for (final id in ['autoPlayNext', 'doubleTapLike', 'shakeToSkip'])
            OndeaSettingsItem(
              id: id,
              group: id == 'autoPlayNext' ? null : 'Gestes',
              terms: [id],
              builder: (_) => const SizedBox(),
            ),
        ],
      );
      expect(section.groups().map((g) => g.$1), ['']);
      expect(section.visibleItems(['shake']), isEmpty);
      BreezeTv.debugSet(false);
      expect(section.groups().map((g) => g.$1), ['Lecture', 'Gestes']);
      expect(section.visibleItems(['shake']), hasLength(1));
    });
  });

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(960, 540) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    themes.themeMode = ThemeMode.dark;
    themes.brightness = Brightness.dark;
    // The real app: the theme pickers change it (Musify.updateAppState).
    await tester.pumpWidget(const RepaintBoundary(child: Musify()));
    NavigationManager.router.go('/home');
    await _pump(tester);
  }

  FocusNode? focused() => FocusManager.instance.primaryFocus;

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await _pump(tester, frames: 4);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await _pump(tester, frames: 6);
  }

  /// Whether the focus is inside the widget with [key].
  bool inside(Key key) {
    final context = focused()?.context;
    if (context == null) return false;
    if (context.widget.key == key) return true;
    var found = false;
    context.visitAncestorElements((e) {
      found = e.widget.key == key;
      return !found;
    });
    return found;
  }

  /// Settings, from the rail, the remote on the first category.
  Future<void> openSettings(WidgetTester tester) async {
    await back(tester); // the rail
    for (
      var i = 0;
      i < 8 && !inside(const ValueKey('breeze-tv-settings'));
      i++
    ) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(inside(const ValueKey('breeze-tv-settings')), isTrue);
    await key(tester, LogicalKeyboardKey.select);
    await _pump(tester);
    expect(find.byType(BreezeTvSettings), findsOneWidget);
    // ignore: avoid_print
    // Breeze 3.1.1: Settings may come back where the remote last was
    // (a row, from an earlier test of this file): Back goes to the
    // categories, as on the TV.
    if (!(focused()?.debugLabel ?? '').startsWith('Breeze TV settings ')) {
      await back(tester);
    }
    expect(focused()?.debugLabel, startsWith('Breeze TV settings '));
    // Up to the first category.
    for (var i = 0; i < 8; i++) {
      await key(tester, LogicalKeyboardKey.arrowUp);
    }
  }

  /// The category under the remote.
  String? category() {
    final label = focused()?.debugLabel ?? '';
    return label.startsWith('Breeze TV settings ')
        ? label.substring('Breeze TV settings '.length)
        : null;
  }

  /// The id of the settings row around the focus (its KeyedSubtree).
  String? rowId() {
    String? id;
    focused()?.context?.visitAncestorElements((e) {
      final widget = e.widget;
      if (widget is KeyedSubtree && widget.key is ValueKey<String>) {
        id = (widget.key! as ValueKey<String>).value;
        return false;
      }
      return true;
    });
    return id;
  }

  bool settingsOnTop(WidgetTester tester) =>
      focused()?.context?.findAncestorWidgetOfExactType<BreezeTvSettings>() !=
      null;

  /// Every category, from the first: their ids in order.
  Future<List<String>> categories(WidgetTester tester) async {
    final ids = <String>[];
    for (var i = 0; i < 10; i++) {
      final id = category();
      if (id == null || ids.contains(id)) break;
      ids.add(id);
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    for (var i = 0; i < ids.length; i++) {
      await key(tester, LogicalKeyboardKey.arrowUp);
    }
    return ids;
  }

  testWidgets('the hidden settings are absent from every category, the '
      'others are all there', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await openSettings(tester);
      final ids = await categories(tester);
      expect(ids, [
        'playback',
        'sound',
        'storage',
        'appearance',
        'sources',
        'about',
      ]);
      final shown = <String>{};
      for (final id in ids) {
        expect(category(), id);
        for (final hidden in _alwaysHidden) {
          expect(find.byKey(ValueKey(hidden)), findsNothing, reason: hidden);
        }
        for (final row in tester.widgetList<KeyedSubtree>(
          find.byWidgetPredicate(
            (w) => w is KeyedSubtree && w.key is ValueKey<String>,
          ),
        )) {
          shown.add((row.key! as ValueKey<String>).value);
        }
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      // No browser here: no GitHub links.
      expect(shown, isNot(contains('reportIssue')));
      // What a TV keeps, at the top of each category (the rest is
      // checked by the walk below, which scrolls).
      expect(
        shown,
        containsAll([
          'autoPlayNext',
          'qualityWifi',
          'soundLayer',
          'equalizer',
          'storagePage',
          'backupPage',
          'palette',
          'themeMode',
          'pureBlack',
          'language',
          'servers',
          'whatsNew',
        ]),
      );
      // The equalizer goes when the TV has none.
      breezeEqualizerAvailable.value = false;
      await _pump(tester, frames: 3);
      for (var i = 0; i < ids.length; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(category(), 'sound');
      expect(find.byKey(const ValueKey('equalizer')), findsNothing);
      expect(find.byKey(const ValueKey('qualityWifi')), findsOneWidget);
    });
  });

  testWidgets('every row takes the remote and OK does something; Back comes '
      'back to it', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await openSettings(tester);
      final ids = await categories(tester);
      final visited = <String>[];
      for (final id in ids) {
        expect(category(), id);
        final menu = focused();
        await key(tester, LogicalKeyboardKey.arrowRight);
        final seen = <FocusNode>{};
        for (var step = 0; step < 40; step++) {
          final node = focused();
          expect(node, isNotNull, reason: '$id: focus lost');
          expect(category(), isNull, reason: '$id: still in the menu');
          if (seen.contains(node)) break;
          seen.add(node!);
          final row = rowId() ?? '${node.debugLabel}';
          visited.add('$id/$row');
          await activate(tester, node, '$id/$row');
          expect(focused(), node, reason: '$id/$row');
          // Along the line (the segments of « Enchaînement »...): Right
          // reaches each one, Left comes back.
          if (node.context?.findAncestorWidgetOfExactType<Slider>() == null) {
            var moves = 0;
            for (var i = 0; i < 6; i++) {
              final from = focused();
              await key(tester, LogicalKeyboardKey.arrowRight);
              if (focused() == from) break;
              expect(category(), isNull, reason: '$id/$row: Right');
              moves++;
              visited.add('$id/$row+$moves');
            }
            for (var i = 0; i < moves; i++) {
              await key(tester, LogicalKeyboardKey.arrowLeft);
            }
            expect(focused(), node, reason: '$id/$row: Left comes back');
          }
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        // Every control of the rows was reached going down.
        expect(seen, isNotEmpty, reason: id);
        // Left: the category again.
        for (var i = 0; i < 6 && category() == null; i++) {
          await key(tester, LogicalKeyboardKey.arrowLeft);
        }
        expect(focused(), menu, reason: '$id: Left comes back');
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      debugPrint('Rows reached with the remote: ${visited.join(', ')}');
      final rows = {for (final v in visited) v.split('/').last};
      expect(rows.intersection(_alwaysHidden), isEmpty);
      expect(
        rows,
        containsAll([
          'autoPlayNext',
          'ensemble',
          'qualityWifi',
          'soundLayer',
          'equalizer',
          'crossfade',
          'sponsorBlock',
          'storagePage',
          'backupPage',
          'palette',
          'themeMode',
          'pureBlack',
          'artworkColors',
          'language',
          'transfer',
          'servers',
          'offlineMode',
          'useProxy',
          'logs',
          'licenses',
        ]),
      );
    });
  });

  testWidgets('Thème: the cards take the remote, OK applies one', (
    tester,
  ) async {
    await tester.runAsync(() async {
      setOngakuPalette(OngakuPalette.base);
      await start(tester);
      await openSettings(tester);
      while (category() != 'appearance') {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(rowId(), 'palette');
      await _capture(tester, 'tv-settings-appearance');
      // OK: the cards, the remote on the theme in use.
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(focused()?.debugLabel, 'Breeze theme ${OngakuPalette.base.name}');
      // Right: the next theme; OK applies it.
      await key(tester, LogicalKeyboardKey.arrowRight);
      final next = OngakuPalette.variants.first;
      expect(focused()?.debugLabel, 'Breeze theme ${next.name}');
      await _capture(tester, 'tv-settings-theme-picker');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(ongakuPalette.value, next);
      expect(focused()?.debugLabel, 'Breeze theme ${next.name}');
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(ongakuPalette.value, OngakuPalette.variants[1]);
      await _capture(tester, 'tv-settings-theme-applied');
      // Left, card after card, then the categories.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused()?.debugLabel, 'Breeze theme ${OngakuPalette.base.name}');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(category(), 'appearance');
      setOngakuPalette(OngakuPalette.base);
    });
  });

  testWidgets('Clair ou sombre: the sheet takes the remote and gives it back', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await start(tester);
      await openSettings(tester);
      while (category() != 'appearance') {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.arrowRight);
      while (rowId() != 'themeMode') {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      final row = focused();
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(settingsOnTop(tester), isFalse);
      expect(focused(), isNot(row));
      expect(focused(), isNot(isA<FocusScopeNode>()));
      await _capture(tester, 'tv-settings-theme-mode');
      // Down to « Clair », OK: applied, the sheet closes, the remote is on
      // the row again.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(themes.themeMode, ThemeMode.light);
      expect(settingsOnTop(tester), isTrue);
      expect(focused(), row);
      // And back to dark through the same sheet.
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(themes.themeMode, ThemeMode.dark);
      expect(focused(), row);
    });
  });

  testWidgets('Couche sonore: a setting of its own, every layer with the '
      'remote', (tester) async {
    await tester.runAsync(() async {
      addTearDown(() {
        soundLayer.value = SoundLayer.none;
        BreezeSoundLayerRow.debugAllow = null;
      });
      await start(tester);
      await openSettings(tester);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(category(), 'sound');
      expect(find.text('Son calibré'), findsNothing);
      await key(tester, LogicalKeyboardKey.arrowRight);
      while (rowId() != 'soundLayer') {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      final row = focused();
      await _capture(tester, 'tv-settings-sound-layer');

      /// OK on the row, down to [layer], OK.
      Future<void> pick(SoundLayer layer) async {
        await key(tester, LogicalKeyboardKey.select);
        await _pump(tester);
        expect(settingsOnTop(tester), isFalse);
        for (var i = 0; i < layer.index; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        if (layer == SoundLayer.vocal) {
          // The last one is on the screen, not under its edge.
          final rect = focused()!.rect;
          expect(rect.bottom, lessThan(540));
          await _capture(tester, 'tv-settings-sound-layers');
        }
        await key(tester, LogicalKeyboardKey.select);
        await _pump(tester);
        expect(focused(), row, reason: layer.name);
      }

      await pick(SoundLayer.rock);
      expect(soundLayer.value, SoundLayer.rock);
      await pick(SoundLayer.vocal);
      expect(soundLayer.value, SoundLayer.vocal);
      expect(find.text('Voix'), findsOneWidget);
      // Auto hears the music: refused, the layer stays and it says why.
      BreezeSoundLayerRow.debugAllow = () async => false;
      await pick(SoundLayer.auto);
      expect(soundLayer.value, SoundLayer.vocal);
      expect(find.textContaining('Auto a besoin du micro'), findsOneWidget);
      BreezeSoundLayerRow.debugAllow = () async => true;
      await pick(SoundLayer.auto);
      expect(soundLayer.value, SoundLayer.auto);
    });
  });

  testWidgets('À propos et aide: the card of the TV launcher', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await openSettings(tester);
      while (category() != 'about') {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await _pump(tester);
      // The last category is whole on the screen.
      expect(focused()!.rect.bottom, lessThan(540 - 27));
      Finder card(String name) => find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName == 'assets/icons/$name',
      );
      expect(card('tv/ongaku.webp'), findsOneWidget);
      expect(card('ondea_banner.webp'), findsNothing);
      final size = tester.getSize(card('tv/ongaku.webp'));
      expect(size.width / size.height, closeTo(16 / 9, 0.01));
      if (_shots) {
        await precacheImage(
          const AssetImage('assets/icons/tv/ongaku.webp'),
          tester.element(card('tv/ongaku.webp')),
        );
        await _pump(tester);
      }
      await _capture(tester, 'tv-settings-about');
      // In the colours of the theme, like the launcher's.
      addTearDown(() => ongakuPalette.value = OngakuPalette.base);
      ongakuPalette.value = OngakuPalette.ai;
      await _pump(tester);
      if (_shots) {
        await precacheImage(
          const AssetImage('assets/icons/tv/ai.webp'),
          tester.element(card('tv/ai.webp')),
        );
        await _pump(tester);
      }
      expect(card('tv/ai.webp'), findsOneWidget);
      expect(card('tv/ongaku.webp'), findsNothing);
      await _capture(tester, 'tv-settings-about-ocean');
    });
  });

  testWidgets('Enchaînement: Left and Right move the slider, Back leaves', (
    tester,
  ) async {
    await tester.runAsync(() async {
      crossfadeMode.value = CrossfadeMode.manual;
      crossfadeSeconds.value = 6;
      addTearDown(() => crossfadeMode.value = CrossfadeMode.off);
      await start(tester);
      await openSettings(tester);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(category(), 'sound');
      final menu = focused();
      await key(tester, LogicalKeyboardKey.arrowRight);
      for (
        var i = 0;
        i < 20 &&
            focused()?.context?.findAncestorWidgetOfExactType<Slider>() == null;
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(
        focused()?.context?.findAncestorWidgetOfExactType<Slider>(),
        isNotNull,
      );
      await _capture(tester, 'tv-settings-slider');
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(crossfadeSeconds.value, 7);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(crossfadeSeconds.value, 5);
      // Up: the segments above; Left walks them, then the categories.
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(
        focused()?.context
            ?.findAncestorWidgetOfExactType<SegmentedButton<CrossfadeMode>>(),
        isNotNull,
      );
      // Every segment: Right to the last (« Mix DJ »), OK picks it.
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      debugPrint('segment: ${focused()?.context?.widget}');
      await key(tester, LogicalKeyboardKey.select);
      expect(crossfadeMode.value, CrossfadeMode.dj);
      for (var i = 0; i < 2; i++) {
        await key(tester, LogicalKeyboardKey.arrowLeft);
      }
      await key(tester, LogicalKeyboardKey.select);
      expect(crossfadeMode.value, CrossfadeMode.auto);
      for (var i = 0; i < 5 && category() == null; i++) {
        await key(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(focused(), menu);
      crossfadeMode.value = CrossfadeMode.manual;
      await _pump(tester, frames: 4);
      // Back from the slider: the category.
      await key(tester, LogicalKeyboardKey.arrowRight);
      await back(tester);
      expect(focused(), menu);
    });
  });

  testWidgets('equalizer bands: OK takes one, Up and Down move it', (
    tester,
  ) async {
    final gains = [0.0, 0.0, 0.0];
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => BreezeTvLayer(child: child!),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  autofocus: true,
                  onPressed: () {},
                  child: const Text('top'),
                ),
                EqualizerBoard(
                  frequencies: const [60, 1000, 14000],
                  gains: gains,
                  min: -15,
                  max: 15,
                  onChanged: (band, gain) => setState(() => gains[band] = gain),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focused()?.debugLabel, startsWith('Breeze equalizer band'));
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
    }
    expect(focused()?.debugLabel, 'Breeze equalizer band 0');
    // Not taken: Up and Down are the remote's.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focused()?.debugLabel, 'Breeze equalizer band 1');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(gains, [0, 2, 0]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(gains, [0, 1, 0]);
    // OK lets it go: Right goes to the next band.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(focused()?.debugLabel, 'Breeze equalizer band 2');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(gains, [0, 1, 0]);
  });

  testWidgets('captures of the root', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await openSettings(tester);
      await _capture(tester, 'tv-settings-root');
      await key(tester, LogicalKeyboardKey.arrowRight);
      await _capture(tester, 'tv-settings-playback-rows');
    });
  }, skip: !_shots);
}

/// OK on the row under the remote: something must happen (a switch turns,
/// a page or a sheet opens, the row unfolds); a page or a sheet is walked
/// a little and Back must bring the remote back to the row.
Future<void> activate(WidgetTester tester, FocusNode row, String name) async {
  FocusNode? focused() => FocusManager.instance.primaryFocus;
  bool? switchValue() =>
      row.context?.findAncestorWidgetOfExactType<Material>() == null
      ? null
      : _switchIn(row.context!);
  // A slider and the segments have their own tests below (OK is not
  // their key).
  final context = row.context;
  if (context == null ||
      context.findAncestorWidgetOfExactType<Slider>() != null ||
      context.findAncestorWidgetOfExactType<SegmentedButton<CrossfadeMode>>() !=
          null) {
    return;
  }
  final settings = tester.element(find.byType(BreezeTvSettings));
  final before = switchValue();
  final size = (row.context?.findRenderObject() as RenderBox?)?.size;
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await _pump(tester, frames: 8);
  expect(tester.takeException(), isNull, reason: name);
  bool inSettings() {
    final context = focused()?.context;
    return context != null &&
        context.findAncestorWidgetOfExactType<BreezeTvSettings>() != null;
  }

  if (!inSettings()) {
    // A page or a sheet: the remote is in it, and walks it.
    for (final arrow in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
    ]) {
      await tester.sendKeyEvent(arrow);
      await _pump(tester, frames: 3);
      expect(focused(), isNotNull, reason: '$name: focus lost');
      expect(tester.takeException(), isNull, reason: name);
    }
    await tester.binding.handlePopRoute();
    await _pump(tester, frames: 8);
    expect(inSettings(), isTrue, reason: '$name: Back');
    expect(ModalRoute.of(settings)?.isCurrent, isTrue, reason: '$name: Back');
    expect(focused(), row, reason: '$name: the remote back on the row');
    return;
  }
  // The row unfolded and gave the remote to what it shows (« Thème »):
  // back to the row with Up.
  final moved = focused() != row;
  if (moved) {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await _pump(tester, frames: 4);
  }
  final after = switchValue();
  final newSize = (row.context?.findRenderObject() as RenderBox?)?.size;
  final changed = moved || before != after || size != newSize;
  if (_silent.contains(name.split('/').last)) return;
  expect(changed, isTrue, reason: '$name: OK did nothing');
  // Put it back as it was (a second OK).
  expect(focused(), row, reason: name);
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await _pump(tester, frames: 8);
  expect(tester.takeException(), isNull, reason: name);
}

/// Rows whose OK shows only a toast or a value elsewhere (nothing to see in
/// the row in a test).
const _silent = <String>{};

bool? _switchIn(BuildContext context) {
  bool? value;
  void visit(Element element) {
    final widget = element.widget;
    if (widget is Switch) {
      value = widget.value;
      return;
    }
    if (value == null) element.visitChildren(visit);
  }

  // From the row's Material down.
  Element? material;
  (context as Element).visitAncestorElements((e) {
    if (e.widget is Material) {
      material = e;
      return false;
    }
    return true;
  });
  material?.visitChildren(visit);
  return value;
}

Future<void> _pump(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_shots) return;
  await _pump(tester, frames: 4);
  await Directory(_shotsDir).create(recursive: true);
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_shotsDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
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

class _NoConnection implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) =>
      Future.error(const SocketException('offline'));

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) =>
      Future.error(const SocketException('offline'));
}

class _FakeExplore implements ExploreSource {
  static const _playlist = ExploreItem(
    kind: ExploreKind.playlist,
    id: 'PLfake0001',
    title: 'Fake playlist',
  );

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    const ExploreSection(title: 'Playlists', items: [_playlist]),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    const ExploreSection(title: 'Top', items: [_playlist]),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => const [];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => const [];
}

void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async => null)
    ..setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    )
    ..setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id'] as String;
          messenger
            ..setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (c) async => <String, dynamic>{},
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.events.$id'),
              _NoEvents(),
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.data.$id'),
              _NoEvents(),
            );
        }
        return <String, dynamic>{};
      },
    );
}

class _NoEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}

/// No real playback from these tests.
class _Transport extends BreezeTvTransport {
  @override
  bool playing = false;

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> seekBy(Duration by) async {}

  @override
  Future<void> playSong(Map song, {List<Map>? list, int index = 0}) async {}
}
