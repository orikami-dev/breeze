// Renders the Ongaku screens to PNG files, without a device or emulator.
//
//   flutter test test/ongaku_screenshots_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/shots
//
// Skipped in a normal `flutter test` run. Seeds a temporary library (local
// songs with generated artwork and lyrics, playlists, history) so every
// screen has something to show.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/bibliotheque/song_selection.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/screens/ongaku_shell.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_math.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/io_service.dart' show applicationDirPath;
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:musify/utilities/flutter_bottom_sheet.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/bottom_sheet_bar.dart';
import 'package:musify/widgets/confirmation_dialog.dart';
import 'package:musify/widgets/custom_bar.dart';
import 'package:musify/widgets/song_bar.dart';
import 'package:ongaku_sound/ongaku_sound.dart';

const _enabled = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/ongaku-shots',
);

final _rootKey = GlobalKey();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late List<Map<String, dynamic>> songs;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ongaku_shots');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    await _loadFonts();
    languageSetting = const Locale('fr');
    themes.themeMode = ThemeMode.dark;
    themes.brightness = Brightness.dark;
    _mockJustAudio();
    _mockPathProvider(directory.path);
    applicationDirPath = directory.path;
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    songs = await _seedLibrary(directory.path);
    await Directory(_outDir).create(recursive: true);
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> shots(
    WidgetTester tester, {
    required String prefix,
    required Size size,
    required EdgeInsets padding,
    required ThemeMode mode,
    required List<String> routes,
    bool player = true,
    bool backdrops = false,
    double? hingeAt,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.view.padding = FakeViewPadding(
      top: padding.top * 3,
      bottom: padding.bottom * 3,
      left: padding.left * 3,
      right: padding.right * 3,
    );
    if (hingeAt != null) {
      // A half folded screen, hinge across it (tabletop posture), in
      // logical pixels like the engine reports it.
      tester.view.displayFeatures = [
        ui.DisplayFeature(
          bounds: Rect.fromLTWH(0, hingeAt, size.width, 0),
          type: ui.DisplayFeatureType.fold,
          state: ui.DisplayFeatureState.postureHalfOpened,
        ),
      ];
    }
    addTearDown(tester.view.reset);
    themes.themeMode = mode;
    themes.brightness = mode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;

    // One real-time zone for the whole run: timers started by the player
    // and the pages are then real timers, not fake ones the test framework
    // would flag as pending at the end.
    await tester.runAsync(() async {
      // A song playing, so the mini player and the player have content.
      await audioHandler.addPlaylistToQueue(songs, replace: true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      audioHandler.mediaItem.add(mapToMediaItem(songs.first));

      await tester.pumpWidget(_App(key: _rootKey, mode: mode));
      await _settle(tester);

      for (final route in routes) {
        NavigationManager.router.go(route);
        await _settle(tester);
        await _capture(tester, '$prefix-${_slug(route)}');
        if (route == '/home/you') {
          for (var i = 1; i <= 2; i++) {
            await tester.drag(
              find.byType(CustomScrollView).last,
              Offset(0, -size.height * 0.7),
            );
            await _settle(tester);
            await _capture(tester, '$prefix-you-$i');
          }
          await tester.drag(
            find.byType(CustomScrollView).last,
            Offset(0, size.height * 3),
          );
          await _settle(tester);
          final history = find.text('Historique');
          if (history.evaluate().isNotEmpty) {
            await tester.tap(history.first);
            await _settle(tester);
            await _capture(tester, '$prefix-you-history');
          }
        }
        if (route == '/settings') {
          // The Thème row unfolded, then folded again.
          final row = find.byIcon(Icons.palette_rounded);
          if (row.evaluate().isNotEmpty) {
            await tester.ensureVisible(row.first);
            await _settle(tester);
            await tester.tap(row.first);
            await _settle(tester, frames: 25);
            await _capture(tester, '$prefix-settings-themes');
            await tester.tap(row.first);
            await _settle(tester, frames: 25);
          }
        }
        if (route == '/settings/sound') {
          await tester.drag(
            find.byType(CustomScrollView).last,
            Offset(0, -size.height * 0.75),
          );
          await _settle(tester);
          await _capture(tester, '$prefix-sound-2');
        }
        if (route == '/explore') {
          // Charts and releases, then the genre and mood tiles.
          for (var i = 1; i <= 2; i++) {
            await tester.drag(
              find.byType(CustomScrollView).first,
              Offset(0, -size.height * 0.8),
            );
            await _settle(tester);
            await _capture(tester, '$prefix-explore-$i');
          }
        }
        if (route == '/home') {
          // The rest of the home page, one screen at a time.
          for (var i = 1; i <= 4; i++) {
            await tester.drag(
              find.byType(CustomScrollView).first,
              Offset(0, -size.height * 0.8),
            );
            await _settle(tester);
            await _capture(tester, '$prefix-home-$i');
          }
        }
      }

      // The Mode doux sheet, from the player's chips (shown with the
      // queue on phones).
      Future<void> crossfadeSheet(BuildContext context) async {
        final chip = find.byIcon(Icons.waves_rounded);
        if (chip.evaluate().isEmpty) return;
        await tester.tap(chip.first);
        await _settle(tester, frames: 15);
        await _capture(tester, '$prefix-player-crossfade');
        Navigator.of(context, rootNavigator: true).pop();
        await _settle(tester);
      }

      if (backdrops) {
        // The glass bars over a white page, a saturated red page and a
        // photo, pushed on the tab's own navigator (under the bars).
        NavigationManager.router.go('/home');
        await _settle(tester);
        for (final backdrop in _Backdrop.values) {
          final page = tester.element(find.byType(CustomScrollView).first);
          // ignore: unawaited_futures
          Navigator.of(page).push(
            PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => _BackdropPage(backdrop),
            ),
          );
          await _settle(tester);
          await _capture(tester, '$prefix-over-${backdrop.name}');
          Navigator.of(page).pop();
          await _settle(tester);
        }
      }

      if (player) {
        NavigationManager.router.go('/home');
        await _settle(tester);
        final context = tester.element(find.byType(OngakuShell));
        // ignore: unawaited_futures
        openOngakuNowPlaying(context);
        await _settle(tester, frames: 20);
        await _capture(tester, '$prefix-player');

        await crossfadeSheet(context);

        // The player's small menus: sleep timer, speed and pitch, ⋯.
        for (final (icon, name) in const [
          (Icons.bedtime_rounded, 'sleep'),
          (Icons.speed_rounded, 'speed'),
          (Icons.more_horiz_rounded, 'more'),
        ]) {
          final button = find.byIcon(icon);
          if (button.evaluate().isEmpty) continue;
          await tester.tap(button.first);
          await _settle(tester, frames: 15);
          await _capture(tester, '$prefix-player-$name');
          Navigator.of(context, rootNavigator: true).pop();
          await _settle(tester);
        }

        await tester.tap(find.byIcon(Icons.format_quote_rounded).first);
        await _settle(tester, frames: 25);
        await _capture(tester, '$prefix-player-lyrics');

        await tester.tap(find.byIcon(Icons.format_list_bulleted_rounded).first);
        await _settle(tester, frames: 15);
        await _capture(tester, '$prefix-player-queue');
        await crossfadeSheet(context);
        // Songs already played show above "À suivre".
        await audioHandler.skipToSong(2);
        await _settle(tester, frames: 15);
        await _capture(tester, '$prefix-player-queue-history');

        Navigator.of(context, rootNavigator: true).pop();
        await _settle(tester);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, frames: 3);
    });
  }

  testWidgets('phone, dark', (tester) async {
    await shots(
      tester,
      prefix: 'phone-dark',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.dark,
      routes: [
        '/home',
        '/library',
        '/search',
        '/settings',
        '/settings/logs',
        '/home/you',
        '/library/localFiles',
        '/library/userSongs/liked',
        '/library/allSongs',
        '/library/playlists',
        '/library/albums',
        '/library/artists',
        '/home/playlist/customId-1',
        '/settings/import-deezer-playlist',
        '/settings/import-apple-music-playlist',
      ],
    );
  }, skip: !_enabled);

  testWidgets('calibrated sound', (tester) async {
    OngakuSoundEngine.supported.value = true;
    soundLayer.value = SoundLayer.rock;
    crossfadeMode.value = CrossfadeMode.auto;
    const earbuds = OutputRoute(
      OutputType.bluetooth,
      'Écouteurs',
      'bt:Écouteurs',
    );
    saveSoundProfile(
      earbuds.id,
      SoundProfile(
        gains: const [0, 0, 1, 0, 0, 1, 3, 5, 4, 2],
        method: ProfileMethod.hearing,
        date: DateTime(2026, 10, 24),
        label: 'Écouteurs',
      ),
    );
    saveSoundProfile(
      'speaker',
      SoundProfile(
        gains: const [3, 3, 2, 0, -2, -1, 0, 1, 2, 3],
        method: ProfileMethod.microphone,
        date: DateTime(2026, 10, 24),
        label: 'Haut-parleur du téléphone',
      ),
    );
    OngakuSoundEngine.route.value = earbuds;
    await shots(
      tester,
      prefix: 'sound-earbuds',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.dark,
      routes: ['/settings/sound', '/settings/sound/hearing'],
      player: false,
    );
    OngakuSoundEngine.route.value = OutputRoute.speaker;
    await shots(
      tester,
      prefix: 'sound-speaker',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.light,
      routes: ['/settings/sound', '/settings/sound/acoustic'],
      player: false,
    );
    OngakuSoundEngine.route.value = const OutputRoute(
      OutputType.car,
      '',
      'car',
    );
    await shots(
      tester,
      prefix: 'sound-car',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.dark,
      routes: ['/settings/sound', '/settings/sound/acoustic'],
      player: false,
    );
  }, skip: !_enabled);

  // Ondéa Glass and some of its variants: the theme cards, Home.
  testWidgets('themes', (tester) async {
    for (final (palette, mode) in [
      (OngakuPalette.ongaku, ThemeMode.light),
      (OngakuPalette.washi, ThemeMode.light),
      (OngakuPalette.sakura, ThemeMode.dark),
      (OngakuPalette.matcha, ThemeMode.light),
      (OngakuPalette.sumi, ThemeMode.dark),
    ]) {
      setOngakuPalette(palette);
      await shots(
        tester,
        prefix: 'theme-${palette.name}-${mode.name}',
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 44, bottom: 24),
        mode: mode,
        routes: ['/settings', '/home'],
        player: false,
      );
    }
    setOngakuPalette(OngakuPalette.ongaku);
  }, skip: !_enabled);

  // The glass bars of Ondéa Glass, by night and by day, over the pages and
  // over a white page, a red page and a photo; then two variants (tinted
  // glass) over the same.
  testWidgets('liquid glass', (tester) async {
    for (final (palette, mode) in [
      (OngakuPalette.ongaku, ThemeMode.dark),
      (OngakuPalette.ongaku, ThemeMode.light),
      (OngakuPalette.sakura, ThemeMode.dark),
      (OngakuPalette.washi, ThemeMode.light),
    ]) {
      setOngakuPalette(palette);
      final base = palette == OngakuPalette.ongaku;
      await shots(
        tester,
        prefix: 'glass-${palette.name}-${mode.name}',
        size: const Size(390, 844),
        padding: const EdgeInsets.only(top: 44, bottom: 24),
        mode: mode,
        routes: base ? ['/home', '/library', '/explore'] : ['/home'],
        player: base && mode == ThemeMode.dark,
        backdrops: true,
      );
    }
    setOngakuPalette(OngakuPalette.ongaku);
  }, skip: !_enabled);

  testWidgets('phone, light', (tester) async {
    await shots(
      tester,
      prefix: 'phone-light',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.light,
      routes: [
        '/home',
        '/explore',
        '/library',
        '/settings',
        '/settings/import-apple-music-playlist',
      ],
      player: false,
    );
  }, skip: !_enabled);

  testWidgets('open foldable, dark', (tester) async {
    await shots(
      tester,
      prefix: 'fold-dark',
      size: const Size(673, 841),
      padding: const EdgeInsets.only(top: 32, bottom: 20),
      mode: ThemeMode.dark,
      routes: ['/home', '/explore', '/library', '/settings'],
    );
  }, skip: !_enabled);

  testWidgets('tablet landscape, light', (tester) async {
    await shots(
      tester,
      prefix: 'tablet-light',
      size: const Size(1280, 800),
      padding: const EdgeInsets.only(top: 24, bottom: 16),
      mode: ThemeMode.light,
      routes: ['/home', '/explore'],
      player: false,
    );
  }, skip: !_enabled);

  testWidgets('home and explore with online content', (tester) async {
    // What the network would bring: a saved Home feed (fresh, so Home does
    // not ask again) and a fake YouTube Music for Explore.
    // Hive writes need the real clock, hence runAsync.
    final previousExplore = ondeaExploreSource;
    final previousFeed = ondeaHomeFeedSource;
    ondeaExploreSource = _ShotExplore();
    ondeaHomeFeedSource = _ShotFeed();
    addTearDown(() {
      ondeaExploreSource = previousExplore;
      ondeaHomeFeedSource = previousFeed;
    });
    await tester.runAsync(() => HomeFeedCache.write(_shotFeed()));

    await shots(
      tester,
      prefix: 'online-phone',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 47, bottom: 34),
      mode: ThemeMode.light,
      routes: [
        '/home',
        '/home/mix/mix-shot-1',
        '/home/mood/energy',
        '/explore',
        '/explore/category/ggMPOshot01',
        '/explore/chart/FR',
      ],
      player: false,
    );
    await shots(
      tester,
      prefix: 'online-fold',
      size: const Size(673, 841),
      padding: const EdgeInsets.only(top: 32, bottom: 20),
      mode: ThemeMode.dark,
      routes: ['/home', '/explore', '/explore/releases'],
      player: false,
    );
    await tester.runAsync(() => Hive.box('cache').delete(HomeFeedCache.key));
  }, skip: !_enabled);

  // Breeze 2.3: Settings grouped by category, on a phone and two panes on
  // the open foldable and a tablet. Run alone with
  // --plain-name 'grouped settings'.
  testWidgets('Breeze 2.3, grouped settings', (tester) async {
    await shots(
      tester,
      prefix: 'reglages-phone-dark',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.dark,
      player: false,
      routes: [
        '/settings',
        '/settings/section/playback',
        '/settings/section/sound',
      ],
    );
    await shots(
      tester,
      prefix: 'reglages-phone-light',
      size: const Size(390, 844),
      padding: const EdgeInsets.only(top: 44, bottom: 24),
      mode: ThemeMode.light,
      player: false,
      routes: ['/settings', '/settings/section/appearance'],
    );
    // The cover screen of the Fold, and a narrow 300 dp phone.
    await shots(
      tester,
      prefix: 'reglages-fold-closed-dark',
      size: const Size(360, 860),
      padding: const EdgeInsets.only(top: 36, bottom: 20),
      mode: ThemeMode.dark,
      player: false,
      routes: ['/settings'],
    );
    await shots(
      tester,
      prefix: 'reglages-narrow-light',
      size: const Size(300, 700),
      padding: const EdgeInsets.only(top: 30, bottom: 16),
      mode: ThemeMode.light,
      player: false,
      routes: ['/settings'],
    );
    await shots(
      tester,
      prefix: 'reglages-fold-open-dark',
      size: const Size(673, 841),
      padding: const EdgeInsets.only(top: 32, bottom: 20),
      mode: ThemeMode.dark,
      player: false,
      routes: ['/settings', '/settings/section/sources'],
    );
    await shots(
      tester,
      prefix: 'reglages-tablet-light',
      size: const Size(1280, 800),
      padding: const EdgeInsets.only(top: 24, bottom: 16),
      mode: ThemeMode.light,
      player: false,
      routes: ['/settings/section/playback'],
    );
  }, skip: !_enabled);

  // Breeze 2.3 « harmonie »: the glass song menu (phone dark and light,
  // open foldable), the selection bar, a swipe to remove held half way, a
  // dialog and a picker. Run alone with --plain-name 'harmonie'.
  testWidgets('Breeze 2.3, harmonie', (tester) async {
    Future<void> boot(
      Size size,
      EdgeInsets padding,
      ThemeMode mode,
      Future<void> Function() body,
    ) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding = FakeViewPadding(
        top: padding.top * 3,
        bottom: padding.bottom * 3,
      );
      addTearDown(tester.view.reset);
      themes.themeMode = mode;
      themes.brightness = mode == ThemeMode.dark
          ? Brightness.dark
          : Brightness.light;
      await tester.runAsync(() async {
        await audioHandler.addPlaylistToQueue(songs, replace: true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        audioHandler.mediaItem.add(mapToMediaItem(songs.first));
        await tester.pumpWidget(_App(key: _rootKey, mode: mode));
        await _settle(tester);
        await body();
        await tester.pumpWidget(const SizedBox.shrink());
        await _settle(tester, frames: 3);
      });
    }

    NavigatorState root() =>
        tester.state<NavigatorState>(find.byType(Navigator).first);

    Future<bool> tapText(String text) async {
      final found = find.text(text);
      if (found.evaluate().isEmpty) return false;
      await tester.tap(found.last, warnIfMissed: false);
      await _settle(tester);
      return true;
    }

    Future<void> songMenu(String prefix, String route) async {
      NavigationManager.router.go(route);
      await _settle(tester);
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -330),
      );
      await _settle(tester);
      await tester.tap(find.byType(OndeaSongMenuButton).first);
      await _settle(tester, frames: 18);
      await _capture(tester, '$prefix-song-menu');
      root().pop();
      await _settle(tester);
    }

    // Long press: the selection bar in place of the dock and mini player,
    // then « Retirer » and its glass dialog.
    Future<void> selection(String prefix, {bool dialog = false}) async {
      // Timers are real in runAsync: hold the finger for real.
      final press = await tester.startGesture(
        tester.getCenter(find.byType(SongBar).first),
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await tester.pump();
      await press.up();
      await _settle(tester, frames: 14);
      if (find.byType(SongBar).evaluate().length > 1) {
        await tester.tap(find.byType(SongBar).at(1), warnIfMissed: false);
        await _settle(tester, frames: 6);
      }
      await _capture(tester, '$prefix-selection');
      if (dialog && await tapText('Retirer')) {
        await _settle(tester, frames: 10);
        await _capture(tester, '$prefix-dialog');
        await tapText('Annuler');
      }
      ondeaLeaveSelection();
      await _settle(tester, frames: 10);
    }

    // A swipe to the left held half way, then past the threshold, the
    // toast, then « Annuler » puts the song back.
    Future<void> swipe(String prefix) async {
      final row = tester.getCenter(find.byType(SongBar).first);
      final gesture = await tester.startGesture(row);
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(-12, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await _settle(tester, frames: 4);
      await _capture(tester, '$prefix-swipe-remove-1');
      for (var i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(-12, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await _settle(tester, frames: 4);
      await _capture(tester, '$prefix-swipe-remove-2');
      await gesture.up();
      await _settle(tester);
      await _capture(tester, '$prefix-swipe-removed');
      await tapText('Annuler');
      await _settle(tester, frames: 8);
      await _capture(tester, '$prefix-swipe-undone');
    }

    // A picker of Settings as Android shows it, a sheet (this host is a
    // desktop, where Musify shows a dialog instead: captured too): the
    // audio quality, through the same helper and the same rows. Then a
    // page menu (the local files' ⋯).
    Future<void> picker(String prefix) async {
      NavigationManager.router.go('/settings/section/playback');
      await _settle(tester);
      final page = tester.element(find.byType(Scaffold).last);
      final l10n = AppLocalizations.of(page)!;
      showCustomBottomSheet(
        page,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BottomSheetBar(
              l10n.audioQualityLow,
              () {},
              false,
              icon: FluentIcons.speaker_1_24_regular,
            ),
            BottomSheetBar(
              l10n.audioQualityMedium,
              () {},
              false,
              icon: FluentIcons.speaker_2_24_regular,
            ),
            BottomSheetBar(
              l10n.audioQualityHigh,
              () {},
              true,
              icon: FluentIcons.speaker_2_24_filled,
            ),
          ],
        ),
      );
      await _settle(tester, frames: 14);
      await _capture(tester, '$prefix-picker');
      closeCurrentBottomSheet();
      await _settle(tester);
      if (await tapText(l10n.audioQuality)) {
        await _settle(tester, frames: 10);
        await _capture(tester, '$prefix-picker-dialog');
        root().pop();
        await _settle(tester);
      }
      NavigationManager.router.go('/library/localFiles');
      await _settle(tester);
      final menu = find.byIcon(Icons.more_horiz_rounded);
      if (menu.evaluate().isNotEmpty) {
        await tester.tap(menu.first);
        await _settle(tester, frames: 14);
        await _capture(tester, '$prefix-menu');
        root().pop();
        await _settle(tester);
      }
      // The segmented control of « Vous » (the theme's, like the chips).
      NavigationManager.router.go('/home/you');
      await _settle(tester);
      await _capture(tester, '$prefix-segments');
      NavigationManager.router.go('/library');
      await _settle(tester);
    }

    const liked = '/library/userSongs/liked';
    await boot(
      const Size(390, 844),
      const EdgeInsets.only(top: 44, bottom: 24),
      ThemeMode.dark,
      () async {
        await songMenu('harmonie-phone-dark', liked);
        await selection('harmonie-phone-dark', dialog: true);
        await swipe('harmonie-phone-dark');
        await songMenu(
          'harmonie-phone-dark-playlist',
          '/home/playlist/customId-1',
        );
        await swipe('harmonie-phone-dark-playlist');
        await picker('harmonie-phone-dark');
      },
    );
    await boot(
      const Size(390, 844),
      const EdgeInsets.only(top: 44, bottom: 24),
      ThemeMode.light,
      () async {
        await songMenu('harmonie-phone-light', liked);
        await selection('harmonie-phone-light', dialog: true);
        await swipe('harmonie-phone-light');
        await picker('harmonie-phone-light');
      },
    );
    await boot(
      const Size(673, 841),
      const EdgeInsets.only(top: 32, bottom: 20),
      ThemeMode.dark,
      () async {
        await songMenu('harmonie-fold-open-dark', liked);
        await selection('harmonie-fold-open-dark', dialog: true);
        await picker('harmonie-fold-open-dark');
      },
    );
    await boot(
      const Size(344, 882),
      const EdgeInsets.only(top: 32, bottom: 20),
      ThemeMode.dark,
      () async {
        await songMenu('harmonie-fold-closed-dark', liked);
        await selection('harmonie-fold-closed-dark');
      },
    );
  }, skip: !_enabled);

  testWidgets('half folded foldables, dark', (tester) async {
    await shots(
      tester,
      prefix: 'tabletop-fold',
      size: const Size(841, 673),
      padding: const EdgeInsets.only(top: 24, bottom: 16),
      mode: ThemeMode.dark,
      routes: ['/home'],
      hingeAt: 336.5,
    );
    await shots(
      tester,
      prefix: 'tabletop-flip',
      size: const Size(412, 915),
      padding: const EdgeInsets.only(top: 32, bottom: 20),
      mode: ThemeMode.dark,
      routes: ['/home'],
      hingeAt: 457.5,
    );
  }, skip: !_enabled);

  // Ondéa 2.0: the main screens on five screen formats, dark then light
  // (phones stay in portrait: OngakuShell locks them under 600 dp).
  // Run alone with --plain-name 'six formats'.
  testWidgets('Breeze 2.0, six formats', (tester) async {
    const formats = <(String, Size, EdgeInsets)>[
      ('small-phone', Size(360, 740), EdgeInsets.only(top: 24, bottom: 16)),
      ('large-phone', Size(412, 915), EdgeInsets.only(top: 32, bottom: 20)),
      ('fold-closed', Size(344, 882), EdgeInsets.only(top: 32, bottom: 20)),
      ('fold-open', Size(673, 841), EdgeInsets.only(top: 32, bottom: 20)),
      ('tablet', Size(1280, 800), EdgeInsets.only(top: 24, bottom: 16)),
    ];
    const only = String.fromEnvironment('ONGAKU_SHOTS_ONLY');
    for (final (name, size, padding) in formats) {
      if (only.isNotEmpty && only != name) continue;
      await shots(
        tester,
        prefix: 'f-$name-dark',
        size: size,
        padding: padding,
        mode: ThemeMode.dark,
        routes: [
          '/home',
          '/explore',
          '/library',
          '/search',
          '/settings',
          '/settings/storage',
          '/settings/audio',
          '/home/customize',
        ],
      );
      await shots(
        tester,
        prefix: 'f-$name-light',
        size: size,
        padding: padding,
        mode: ThemeMode.light,
        routes: [
          '/home',
          '/explore',
          '/library',
          '/settings/taste',
          '/settings/transfer',
          '/recap',
        ],
        player: false,
      );
    }
  }, skip: !_enabled);

  testWidgets('theme mode picker (real app widget)', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errors.add;
    await tester.runAsync(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
            const EventChannel('receive_sharing_intent/events-text'),
            _NoEvents(),
          );
      shouldWeCheckUpdates.value = false;
      await tester.pumpWidget(const RepaintBoundary(child: Musify()));
      await _settle(tester);
      NavigationManager.router.go('/settings');
      await _settle(tester);
      await _capture(tester, 'theme-start');
      for (final mode in ['Clair', 'Système', 'Sombre']) {
        tester
            .widgetList<CustomBar>(find.byType(CustomBar))
            .firstWhere((b) => b.tileName == 'Clair ou sombre')
            .onTap!();
        await _settle(tester);
        await _capture(tester, 'theme-sheet-$mode');
        tester
            .widgetList<BottomSheetBar>(find.byType(BottomSheetBar))
            .firstWhere((b) => b.title == mode)
            .onTap();
        await _settle(tester);
        await _capture(tester, 'theme-$mode');
      }
      // The sponsor section at the bottom of the settings.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
      await _settle(tester);
      await _capture(tester, 'settings-bottom');
      NavigationManager.router.go('/settings/about');
      await _settle(tester);
      await _capture(tester, 'about');
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
      await _settle(tester);
      await _capture(tester, 'about-bottom');
      NavigationManager.router.go('/settings');
      await _settle(tester);
      for (final dangerous in [true, false]) {
        final context = tester.element(find.byType(CustomBar).first);
        // ignore: unawaited_futures
        showDialog<void>(
          context: context,
          builder: (_) => ConfirmationDialog(
            confirmationMessage:
                "Êtes-vous sûr de vouloir effacer l'historique de recherche ?",
            submitMessage: 'Confirmer',
            isDangerous: dangerous,
            onCancel: () {},
            onSubmit: () {},
          ),
        );
        await _settle(tester);
        await _capture(tester, 'confirm-${dangerous ? 'danger' : 'normal'}');
        Navigator.of(context, rootNavigator: true).pop();
        await _settle(tester);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, frames: 3);
    });
    FlutterError.onError = old;
    for (final e in errors) {
      // ignore: avoid_print
      print('ERROR: ${e.exceptionAsString()}\n${e.stack}');
    }
    expect(errors, isEmpty);
  }, skip: !_enabled);

  // Breeze 2.1 motion: the player growing out of the mini player and back
  // (phone, and the open foldable's side panel), a tab change following
  // the dock's lens. Run alone with --plain-name 'Breeze 2.1 motion'.
  testWidgets('Breeze 2.1 motion', (tester) async {
    Future<void> frames(String prefix, List<int> steps) async {
      var elapsed = 0;
      for (final ms in steps) {
        await tester.pump(Duration(milliseconds: ms - elapsed));
        elapsed = ms;
        await _capture(tester, '$prefix-${ms}ms');
      }
    }

    for (final (name, size, padding, mode) in const [
      (
        'phone',
        Size(412, 915),
        EdgeInsets.only(top: 32, bottom: 20),
        ThemeMode.dark,
      ),
      (
        'fold-open',
        Size(1180, 824),
        EdgeInsets.only(top: 24, bottom: 16),
        ThemeMode.light,
      ),
      (
        'fold-portrait',
        Size(673, 841),
        EdgeInsets.only(top: 32, bottom: 20),
        ThemeMode.dark,
      ),
    ]) {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.padding = FakeViewPadding(
        top: padding.top * 2,
        bottom: padding.bottom * 2,
      );
      addTearDown(tester.view.reset);
      themes.themeMode = mode;
      themes.brightness = mode == ThemeMode.dark
          ? Brightness.dark
          : Brightness.light;
      await tester.runAsync(() async {
        await audioHandler.addPlaylistToQueue(songs, replace: true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        audioHandler.mediaItem.add(mapToMediaItem(songs.first));
        await tester.pumpWidget(_App(key: _rootKey, mode: mode));
        NavigationManager.router.go('/home');
        await _settle(tester);
        await _capture(tester, 'motion-$name-0-home');

        // The player grows out of the pill.
        final context = tester.element(find.byType(OngakuShell));
        // ignore: unawaited_futures
        openOngakuNowPlaying(context);
        await tester.pump();
        await frames('motion-$name-1-open', [60, 140, 220, 320]);
        await _settle(tester, frames: 10);
        await _capture(tester, 'motion-$name-2-player');

        // Dragged down by a finger, then let go: back into the pill.
        final gesture = await tester.startGesture(
          Offset(size.width - 60, padding.top + 40),
        );
        for (var i = 0; i < 12; i++) {
          await gesture.moveBy(const Offset(0, 22));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await _capture(tester, 'motion-$name-3-dragged');
        await gesture.up();
        await tester.pump();
        await frames('motion-$name-4-close', [80, 160]);
        await _settle(tester, frames: 8);
        await _capture(tester, 'motion-$name-5-closed');

        // A tab change, the page following the lens.
        await tester.tap(find.text('Bibliothèque').first);
        await tester.pump();
        await frames('motion-$name-6-tab', [50, 110]);
        await _settle(tester);

        if (name == 'phone') {
          // The video full screen: a cross-fade in, its ways back shown at
          // once, then a cross-fade out.
          // ignore: unawaited_futures
          openLiveVideo(
            tester.element(find.byType(OngakuShell)),
            title: 'Radio Kyoto',
            url: () => Completer<Uri>().future,
          );
          await tester.pump();
          await frames('motion-$name-7-video', [120, 240]);
          await _settle(tester, frames: 6);
          await _capture(tester, 'motion-$name-8-video-open');
          await tester.tapAt(Offset(size.width / 2, size.height / 2));
          await tester.pump();
          await frames('motion-$name-9-video-back', [100]);
          await _settle(tester, frames: 6);
        }

        await audioHandler.stop();
        await tester.pumpWidget(const SizedBox.shrink());
        await _settle(tester, frames: 3);
      });
    }
  }, skip: !_enabled);
}

class _App extends StatelessWidget {
  const _App({super.key, required this.mode});

  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    // Android look (page transitions, platform rows) without touching the
    // global platform override, which tests must leave alone.
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp.router(
        themeMode: mode,
        theme: theme,
        darkTheme: theme,
        scrollBehavior: const OngakuScrollBehavior(),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: languageSetting,
        routerConfig: NavigationManager.router,
      ),
    );
  }
}

enum _Backdrop { white, red, photo }

/// A page of one kind of content, to see the glass bars over it.
class _BackdropPage extends StatelessWidget {
  const _BackdropPage(this.kind);

  final _Backdrop kind;

  @override
  Widget build(BuildContext context) {
    if (kind == _Backdrop.photo) {
      return const Scaffold(
        body: SizedBox.expand(child: CustomPaint(painter: _PhotoPainter())),
      );
    }
    final red = kind == _Backdrop.red;
    final ink = red ? Colors.white : const Color(0xFF111111);
    return Scaffold(
      backgroundColor: red ? const Color(0xFFE3141B) : Colors.white,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
        children: [
          Text(
            red ? 'Rouge' : 'Blanc',
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
          ),
          for (var i = 0; i < 30; i++)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                'Ligne $i : du texte sous le verre, des titres et des '
                'artistes qui défilent sous les barres.',
                style: TextStyle(
                  fontSize: i.isEven ? 16 : 22,
                  fontWeight: i.isEven ? FontWeight.w400 : FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A sunset over a lake: bright sky, dark mountains, glints on the water,
/// a white cloud low on the left, so the bars sit over light and dark.
class _PhotoPainter extends CustomPainter {
  const _PhotoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, h * 0.62),
            [
              const Color(0xFF1B2A5C),
              const Color(0xFFE0703A),
              const Color(0xFFFFD98A),
            ],
            [0, 0.65, 1],
          ),
      )
      ..drawCircle(
        Offset(w * 0.68, h * 0.55),
        70,
        Paint()
          ..color = const Color(0xFFFFE9B0)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30),
      )
      ..drawCircle(
        Offset(w * 0.68, h * 0.55),
        34,
        Paint()..color = const Color(0xFFFFF8E1),
      );
    final far = Path()..moveTo(0, h * 0.62);
    final near = Path()..moveTo(0, h * 0.7);
    for (var x = 0.0; x <= w; x += 10) {
      far.lineTo(x, h * (0.56 + 0.05 * math.sin(x / 37) * math.cos(x / 91)));
      near.lineTo(x, h * (0.64 + 0.04 * math.sin(x / 23 + 1)));
    }
    far
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    near
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    // The lake, from the shore down, with glints of the sun.
    canvas
      ..drawPath(far, Paint()..color = const Color(0xFF4A3557))
      ..drawPath(near, Paint()..color = const Color(0xFF1C1F33))
      ..drawRect(
        Rect.fromLTWH(0, h * 0.74, w, h * 0.26),
        Paint()
          ..shader = ui.Gradient.linear(Offset(0, h * 0.74), Offset(0, h), [
            const Color(0xFFF0A050),
            const Color(0xFF203058),
          ]),
      );
    final glint = Paint()..color = const Color(0xFFFFF3D0);
    for (var i = 0; i < 14; i++) {
      final y = h * 0.76 + i * 15.0;
      final half = 60.0 - i * 3.5;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(w * 0.68 - half, y, w * 0.68 + half, y + 4),
          const Radius.circular(2),
        ),
        glint,
      );
    }
    canvas.drawOval(
      Rect.fromLTWH(-30, h * 0.8, w * 0.5, 90),
      Paint()
        ..color = Colors.white
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    // Dark reeds on the right.
    final reed = Paint()
      ..color = const Color(0xFF0B0D14)
      ..strokeWidth = 3;
    for (var i = 0; i < 16; i++) {
      final x = w * 0.8 + i * 6.0;
      canvas.drawLine(Offset(x, h), Offset(x + 8, h * 0.82 + i % 4 * 12), reed);
    }
  }

  @override
  bool shouldRepaint(_PhotoPainter oldDelegate) => false;
}

Future<void> _settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
}

String _slug(String route) =>
    route.replaceAll('/', '-').replaceAll(RegExp('^-'), '');

/// Answers just_audio's platform calls so queueing works without a device.
void _mockJustAudio() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        // The player reports itself ready, so songs load without waiting
        // for the 30 s transition timeout.
        messenger
          ..setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (c) async => c.method == 'load'
                ? {'duration': 200 * 1000 * 1000}
                : <String, dynamic>{},
          )
          ..setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.events.$id'),
            _ReadyEvents(),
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

void _mockPathProvider(String dir) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => dir,
      );
}

class _NoEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}

class _ReadyEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    events.success({
      'processingState': 2, // ready
      'updateTime': DateTime.now().millisecondsSinceEpoch,
      'updatePosition': 0,
      'bufferedPosition': 30 * 1000 * 1000,
      'duration': 200 * 1000 * 1000,
      'currentIndex': 0,
      'icyMetadata': null,
      'androidAudioSessionId': null,
    });
  }

  @override
  void onCancel(Object? arguments) {}
}

/// Loads every font of the app (Inter, icons) so the screenshots use them.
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

/// Four local songs with generated artwork and one .lrc, liked songs,
/// history and two playlists.
Future<List<Map<String, dynamic>>> _seedLibrary(String dir) async {
  const titles = [
    ('Sakura Night', 'Hikari Ensemble', [0xFFE91E63, 0xFF3F51B5]),
    ('Paper Cranes', 'Nami', [0xFF00BCD4, 0xFF1A237E]),
    ('Washi Dreams', 'Hikari Ensemble', [0xFFFF9800, 0xFFB71C1C]),
    ('Tokyo Rain', 'Kazu', [0xFF4CAF50, 0xFF004D40]),
  ];
  final songs = <Map<String, dynamic>>[];
  for (var i = 0; i < titles.length; i++) {
    final (title, artist, colors) = titles[i];
    final art = '$dir/art$i.png';
    await File(art).writeAsBytes(await _artwork(colors[0], colors[1]));
    final audio = '$dir/song$i.mp3';
    await File(audio).writeAsString('');
    {
      await File('$dir/song$i.lrc').writeAsString(
        '[00:00.50]Walking through the neon rain\n'
        '[00:04.00]Paper cranes above the train\n'
        '[00:08.00]Every fold a secret name\n'
        '[00:12.00]Light is falling, I remain\n'
        '[00:16.00]Hold the sky and let it go\n'
        '[00:20.00]Colours drifting soft and slow\n'
        '[00:24.00]Sakura night, sakura night\n'
        '[00:28.00]Fold the dark into the light\n',
      );
    }
    songs.add({
      'id': 'local_seed$i',
      'ytid': 'local_seed$i',
      'title': title,
      'artist': artist,
      'album': 'Origami',
      'audioPath': audio,
      'artworkPath': art,
      'highResImage': '',
      'lowResImage': '',
      'isLive': false,
      'isLocal': true,
      'dateAdded': 1700000000000 + i,
      'duration': 200 + i * 17,
    });
  }
  localSongs.value = songs;
  userRecentlyPlayed.value = [...songs.reversed];
  // A few months of listening for the "Vous" page.
  wrappedEnabled.value = true;
  final now = DateTime.now();
  for (var back = 4; back >= 0; back--) {
    final when = DateTime(now.year, now.month - back, 10);
    for (var i = 0; i < songs.length; i++) {
      final plays = (songs.length - i) + back % 3;
      for (var p = 0; p < plays; p++) {
        listeningStatsService.recordListening(
          songs[i],
          Duration(seconds: 150 + 20 * i + 30 * back),
          incrementPlayCount: true,
          listenedAt: when,
        );
      }
    }
  }
  userLikedSongsList.value = songs.take(2).toList();
  userCustomPlaylists.value = [
    {
      'ytid': 'customId-1',
      'title': 'Soirée papier',
      'source': 'user-created',
      'image': '$dir/art1.png',
      'list': songs,
    },
    {
      'ytid': 'customId-2',
      'title': 'Matin calme',
      'source': 'user-created',
      'image': '$dir/art3.png',
      'list': songs.take(2).toList(),
    },
  ];
  userLikedPlaylists.value = [
    {
      'ytid': 'PLseed1',
      'title': 'Lo-fi origami beats',
      'image': '$dir/art2.png',
      'source': 'youtube',
      'list': songs,
    },
    {
      'ytid': 'MPREalbum1',
      'title': 'Paper Moons',
      'artist': 'Hikari Ensemble',
      'image': '$dir/art3.png',
      'source': 'youtube',
      'isAlbum': true,
      'list': songs,
    },
    {
      'ytid': 'UCartist1',
      'title': 'Hikari Ensemble',
      'image': '$dir/art1.png',
      'source': 'youtube-artist',
    },
  ];
  pinnedPlaylistIds.value = ['PLseed1', 'customId-1', 'UCartist1'];
  searchHistoryNotifier.value = ['lofi hip hop', 'city pop', 'joe hisaishi'];
  return songs;
}

Future<Uint8List> _artwork(int from, int to) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(400, 400);
  canvas
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(400, 400), [
          Color(from),
          Color(to),
        ]),
    )
    ..drawCircle(
      const Offset(260, 150),
      90,
      Paint()..color = Colors.white.withValues(alpha: 0.25),
    )
    ..drawCircle(
      const Offset(120, 290),
      60,
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
  final image = await recorder.endRecording().toImage(400, 400);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

// ------------------------------------------------ online content (fake)

Map<String, dynamic> _shotSong(int i) {
  const titles = [
    'Neon Lanterns',
    'Origami Heart',
    'Midnight Ferry',
    'Glass Garden',
    'Paper Planes',
    'Silver Tide',
    'Moonlit Steps',
    'Velvet Sky',
    'Summer Static',
    'Ink & Rain',
    'Golden Hour',
    'Northern Lines',
  ];
  const artists = ['Hikari Ensemble', 'Nami', 'Kazu', 'Lumen Park'];
  return {
    'ytid': 'shot${i.toString().padLeft(7, '0')}',
    'title': titles[i % titles.length],
    'artist': artists[i % artists.length],
    'image': '',
    'lowResImage': '',
    'highResImage': '',
    'isLive': false,
  };
}

HomeFeed _shotFeed() => HomeFeed(
  mixDay: dayKey(DateTime.now()),
  mixes: [
    for (var n = 1; n <= 3; n++)
      HomeMix(
        id: 'mix-shot-$n',
        number: n,
        artists: const ['Nami', 'Kazu', 'Hikari Ensemble'],
        songs: [for (var i = 0; i < 12; i++) _shotSong(i + n)],
      ),
  ],
  releases: [
    for (var i = 0; i < 6; i++)
      {
        'ytid': 'MPREb_shot$i',
        'title': ['Paper Moons', 'Lanterns', 'Tide EP', 'Kumo'][i % 4],
        'artist': ['Nami', 'Kazu', 'Lumen Park'][i % 3],
        'year': '2026',
        'releaseType': i.isEven ? 'Album' : 'Single',
        'source': 'youtube-album',
        'isAlbum': true,
      },
  ],
  because: HomeBecause(
    seed: _shotSong(1),
    songs: [for (var i = 0; i < 8; i++) _shotSong(i + 4)],
  ),
);

class _ShotFeed implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) async => null;

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) async => [];
}

class _ShotExplore implements ExploreSource {
  static List<ExploreItem> _songs(int from) => [
    for (var i = 0; i < 10; i++)
      ExploreItem(
        kind: ExploreKind.song,
        id: _shotSong(i + from)['ytid'] as String,
        title: _shotSong(i + from)['title'] as String,
        subtitle: _shotSong(i + from)['artist'] as String,
      ),
  ];

  static List<ExploreItem> _playlists(String prefix) => [
    for (var i = 0; i < 6; i++)
      ExploreItem(
        kind: ExploreKind.playlist,
        id: 'PLshot$prefix$i',
        title: '$prefix ${i + 1}',
        subtitle: 'YouTube Music',
      ),
  ];

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    ExploreSection(title: 'Playlists du moment', items: _playlists('Mix')),
    ExploreSection(title: 'Titres', items: _songs(2)),
    ExploreSection(title: 'Sélection', items: _playlists('Selection')),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    ExploreSection(title: 'Top titres', items: _songs(0)),
    ExploreSection(title: 'Tendances', items: _songs(5)),
    ExploreSection(
      title: 'Top artistes',
      items: [
        for (final (i, name) in ['Nami', 'Kazu', 'Lumen Park'].indexed)
          ExploreItem(kind: ExploreKind.artist, id: 'UCshot$i', title: name),
      ],
    ),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [
    ExploreCategory(
      title: 'Détente',
      params: 'ggMPOshot01',
      color: 0xFF2E7D32,
      group: 'Humeurs et moments',
    ),
    ExploreCategory(
      title: 'Fête',
      params: 'ggMPOshot02',
      color: 0xFFD81B60,
      group: 'Humeurs et moments',
    ),
    ExploreCategory(
      title: 'Concentration',
      params: 'ggMPOshot03',
      color: 0xFF3949AB,
      group: 'Humeurs et moments',
    ),
    ExploreCategory(
      title: 'Entraînement',
      params: 'ggMPOshot04',
      color: 0xFFF4511E,
      group: 'Humeurs et moments',
    ),
    ExploreCategory(
      title: 'Pop',
      params: 'ggMPOshot05',
      color: 0xFF8E24AA,
      group: 'Genres',
    ),
    ExploreCategory(
      title: 'Hip-hop',
      params: 'ggMPOshot06',
      color: 0xFFFFB300,
      group: 'Genres',
    ),
    ExploreCategory(
      title: 'Rock',
      params: 'ggMPOshot07',
      color: 0xFFC62828,
      group: 'Genres',
    ),
    ExploreCategory(
      title: 'Électro',
      params: 'ggMPOshot08',
      color: 0xFF00ACC1,
      group: 'Genres',
    ),
    ExploreCategory(
      title: 'Jazz',
      params: 'ggMPOshot09',
      color: 0xFF6D4C41,
      group: 'Genres',
    ),
    ExploreCategory(
      title: 'Classique',
      params: 'ggMPOshot10',
      color: 0xFF546E7A,
      group: 'Genres',
    ),
  ];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => [
    ExploreSection(
      title: 'Nouveaux albums et singles',
      items: [
        for (var i = 0; i < 8; i++)
          ExploreItem(
            kind: ExploreKind.album,
            id: 'MPREb_shot$i',
            title: ['Paper Moons', 'Lanterns', 'Tide EP', 'Kumo'][i % 4],
            subtitle: ['Nami', 'Kazu', 'Lumen Park'][i % 3],
          ),
      ],
    ),
    ExploreSection(title: 'Nouveaux clips', items: _songs(3)),
  ];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [
    ExploreSection(title: query, items: _playlists('Energy')),
  ];
}
