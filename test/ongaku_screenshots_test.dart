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

import 'package:audio_service/audio_service.dart';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/bibliotheque/backup_page.dart'
    show ondeaBackupPath;
import 'package:musify/ongaku/bibliotheque/song_selection.dart';
import 'package:musify/ongaku/credits/credits_service.dart';
import 'package:musify/ongaku/credits/credits_sheet.dart';
import 'package:musify/ongaku/credits/musicbrainz_credits.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/tile_art.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart';
import 'package:musify/ongaku/home/greetings.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/invite/guest_session.dart';
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_section.dart';
import 'package:musify/ongaku/sauvegarde/auto_backup_service.dart';
import 'package:musify/ongaku/sauvegarde/backup_folder.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/screens/ongaku_shell.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/ongaku/sound/sound_math.dart';
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/ongaku/storage/artwork/cover_lookup.dart'
    show PoliteRateLimiter;
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';
import 'package:musify/ongaku/visuel/artwork_theme.dart';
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

import 'support/fake_backup_folder.dart';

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
    // The real, blurred shadows (tests draw them solid by default).
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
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
      // Paused and ready: the play buttons show their icon, not a spinner.
      audioHandler.playbackState.add(
        audioHandler.playbackState.value.copyWith(
          processingState: AudioProcessingState.ready,
          playing: false,
        ),
      );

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
    // Breeze 3.1 (breeze31-sorties-seed): two releases of a followed
    // artist, one of them also in the feed.
    BreezeSorties.state.value = SortiesState(
      releases: [
        for (final (id, title, type) in [
          ('MPREb_follow', 'Origami Rain', 'Single'),
          ('MPREb_shot0', 'Paper Moons', 'Album'),
        ])
          SortieRelease(
            id: id,
            title: title,
            artist: 'Nami',
            artistId: 'UCnami',
            foundAt: DateTime(2026, 12, 18),
            year: 2026,
            type: type,
          ),
      ],
    );
    addTearDown(() => BreezeSorties.state.value = const SortiesState());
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

  // Breeze 2.3: pictures on the genre and mood tiles (Explore and Search,
  // phone and open Fold, dark and light) and two boards of Home greetings.
  // Covers are drawn here (no network in tests). Run alone with
  // --plain-name 'accueil'.
  testWidgets('Breeze 2.3, accueil tiles and greetings', (tester) async {
    final covers = <Uint8List>[];
    await tester.runAsync(() async {
      for (var i = 0; i < 18; i++) {
        covers.add(await _shotCover(i));
      }
      final box = Hive.box('cache');
      await box.delete(ExploreKeys.moods('fr'));
      await box.delete('${ExploreKeys.moods('fr')}_date');
    });
    final previousExplore = ondeaExploreSource;
    ondeaExploreSource = _TileShotExplore();
    BreezeTileArt.resetForTests();
    BreezeTileArt.allowed = () => true;
    BreezeTileArt.provider = (url) {
      final base = url.split('=').first;
      final index =
          base.codeUnits.fold(0, (a, b) => a * 31 + b) % covers.length;
      return MemoryImage(covers[index.abs()]);
    };
    BreezeTileArt.radioStations = (tag) async => [
      for (var i = 0; i < 4; i++) 'https://radio.example/$tag-logo-$i.png',
    ];
    addTearDown(() {
      ondeaExploreSource = previousExplore;
      BreezeTileArt.layout = TileArtLayout.single;
    });

    Future<void> boot(
      String prefix,
      Size size,
      EdgeInsets padding,
      ThemeMode mode,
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
        await tester.pumpWidget(_App(key: _rootKey, mode: mode));
        await _settle(tester);
        NavigationManager.router.go('/explore');
        await _settle(tester);
        final header = find.text('Humeurs et moments');
        for (var i = 0; i < 8 && header.evaluate().isEmpty; i++) {
          await tester.drag(
            find.byType(CustomScrollView).first,
            Offset(0, -size.height * 0.6),
          );
          await _settle(tester, frames: 4);
        }
        if (header.evaluate().isNotEmpty) {
          await tester.ensureVisible(header);
          await _settle(tester, frames: 4);
          await tester.drag(
            find.byType(CustomScrollView).first,
            Offset(0, size.height * 0.5 - tester.getTopLeft(header).dy),
          );
        }
        await _settle(tester, frames: 25);
        await _capture(tester, '$prefix-explore-moods');
        NavigationManager.router.go('/search');
        await _settle(tester, frames: 25);
        await _capture(tester, '$prefix-search-browse');
        await tester.pumpWidget(const SizedBox.shrink());
        await _settle(tester, frames: 3);
      });
    }

    const phone = Size(390, 844);
    const phonePadding = EdgeInsets.only(top: 47, bottom: 34);
    const fold = Size(673, 841);
    const foldPadding = EdgeInsets.only(top: 32, bottom: 20);
    for (final layout in TileArtLayout.values) {
      BreezeTileArt.layout = layout;
      await boot(
        'tiles-${layout.name}-phone-dark',
        phone,
        phonePadding,
        ThemeMode.dark,
      );
    }
    BreezeTileArt.layout = TileArtLayout.single;
    await boot('tiles-phone-light', phone, phonePadding, ThemeMode.light);
    await boot('tiles-fold-dark', fold, foldPadding, ThemeMode.dark);
    await boot('tiles-fold-light', fold, foldPadding, ThemeMode.light);
    // Before the pictures arrive: the plain gradients, without the disc.
    BreezeTileArt.resetForTests();
    BreezeTileArt.allowed = () => false;
    await tester.runAsync(() async {
      final box = Hive.box('cache');
      for (final key in box.keys.toList()) {
        final name = key.toString();
        if (name.startsWith('breeze_tile_art') ||
            name.startsWith('ondea_explore_category') ||
            name.startsWith('ondea_explore_search')) {
          await box.delete(key);
        }
      }
    });
    await boot(
      'tiles-fallback-phone-dark',
      phone,
      phonePadding,
      ThemeMode.dark,
    );

    // Greeting boards: Home's title row at the cover-screen width.
    for (final language in ['fr', 'en']) {
      final pool = greetingPool(language)!;
      final ids = language == 'fr'
          ? [
              'fr.bonjour',
              'fr.deja_debout',
              'fr.bien_dormi',
              'fr.bon_appetit',
              'fr.pause_musique',
              'fr.bel_apres_midi',
              'fr.enfin_vendredi',
              'fr.bon_dimanche',
              'fr.longtemps',
              'fr.fidele',
              'fr.fete_musique',
              'fr.douce_nuit',
            ]
          : [
              'en.good_morning',
              'en.up_early',
              'en.coffee_song',
              'en.enjoy_lunch',
              'en.tea_tune',
              'en.good_afternoon',
              'en.friday_last',
              'en.slow_sunday',
              'en.long_time',
              'en.keeping_beat',
              'en.music_day',
              'en.still_up',
            ];
      final greetings = [
        for (final id in ids) pool.firstWhere((g) => g.id == id),
      ];
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        tester.view.physicalSize = const Size(344, 12 * 74 + 24) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.runAsync(() async {
          await tester.pumpWidget(
            RepaintBoundary(
              child: MaterialApp(
                theme: mode == ThemeMode.dark
                    ? ThemeData.dark()
                    : ThemeData.light(),
                home: Builder(
                  builder: (context) {
                    final scheme = mode == ThemeMode.dark
                        ? const ColorScheme.dark()
                        : const ColorScheme.light();
                    return Material(
                      color: mode == ThemeMode.dark
                          ? const Color(0xFF121414)
                          : const Color(0xFFF7F7F7),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Column(
                          children: [
                            for (final (i, g) in greetings.indexed)
                              _GreetingBoardRow(
                                greeting: g,
                                scheme: scheme,
                                caption: _greetingCaptions[i],
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          await _settle(tester, frames: 3);
          await _capture(tester, 'greetings-$language-${mode.name}');
        });
      }
    }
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

  // Breeze 2.4 « fold »: the wide player with the lyrics and the queue in
  // cards of their own (lecteur/fold_layout.dart), and « Crédits ». Run
  // alone with --plain-name 'Breeze 2.4 fold'; ONGAKU_SHOTS_ONLY picks
  // formats by name prefix.
  testWidgets('Breeze 2.4 fold', (tester) async {
    const formats = <(String, Size, ThemeMode, bool)>[
      ('fold-portrait-dark', Size(700, 840), ThemeMode.dark, true),
      ('fold-portrait-light', Size(700, 840), ThemeMode.light, false),
      ('fold-landscape-dark', Size(880, 700), ThemeMode.dark, true),
      ('fold-landscape-light', Size(880, 700), ThemeMode.light, false),
      ('tablet-dark', Size(1280, 800), ThemeMode.dark, false),
      ('tablet-light', Size(1280, 800), ThemeMode.light, false),
      ('small-tablet-dark', Size(600, 960), ThemeMode.dark, false),
      ('credits-phone-dark', Size(390, 844), ThemeMode.dark, false),
      ('credits-fold-light', Size(700, 840), ThemeMode.light, false),
    ];
    const only = String.fromEnvironment('ONGAKU_SHOTS_ONLY');
    for (final (name, size, mode, toggles) in formats) {
      if (only.isNotEmpty && !name.startsWith(only)) continue;
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.padding = const FakeViewPadding(top: 56, bottom: 36);
      addTearDown(tester.view.reset);
      themes.themeMode = mode;
      themes.brightness = mode == ThemeMode.dark
          ? Brightness.dark
          : Brightness.light;
      await tester.runAsync(() async {
        await Hive.box('settings').delete('breezeFoldPlayer');
        await audioHandler.addPlaylistToQueue(songs, replace: true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        audioHandler.mediaItem.add(mapToMediaItem(songs.first));
        await tester.pumpWidget(_App(key: _rootKey, mode: mode));
        await _settle(tester);
        NavigationManager.router.go('/home');
        await _settle(tester);
        final context = tester.element(find.byType(OngakuShell));
        // ignore: unawaited_futures
        openOngakuNowPlaying(context);
        await _settle(tester, frames: 25);
        if (name.startsWith('credits')) {
          // ignore: unawaited_futures
          showOndeaCredits(
            tester.element(find.byType(OngakuNowPlayingPage)),
            songs.first,
            service: OndeaCredits(
              musicBrainz: MusicBrainzCredits(
                client: _fakeMusicBrainz(),
                limiter: PoliteRateLimiter(Duration.zero),
              ),
              store: MemoryCreditsStore(),
            ),
          );
          await _settle(tester, frames: 25);
          await _capture(tester, 'fold-$name');
        } else {
          await _capture(tester, 'fold-$name-both');
          if (toggles) {
            // The lyrics hidden: the queue takes the room.
            await tester.tap(find.byIcon(Icons.format_quote_rounded).first);
            await _settle(tester, frames: 15);
            await _capture(tester, 'fold-$name-queue');
            // The lyrics back, the queue hidden.
            await tester.tap(find.byIcon(Icons.format_quote_rounded).first);
            await _settle(tester, frames: 8);
            await tester.tap(
              find.byIcon(Icons.format_list_bulleted_rounded).first,
            );
            await _settle(tester, frames: 15);
            await _capture(tester, 'fold-$name-lyrics');
          }
        }
        Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
        await _settle(tester);
        await tester.pumpWidget(const SizedBox.shrink());
        await _settle(tester, frames: 3);
      });
    }
  }, skip: !_enabled);

  // Ondéa 2.0: the main screens on five screen formats, dark then light
  // (phones stay in portrait: OngakuShell locks them under 600 dp).
  // Breeze 2.4 « Couleurs de la pochette »: Home, Library and the player
  // with the option on, for a warm, a cold, a near-white and a near-black
  // cover, by night and by day, on a phone and an open Fold; the two rows
  // in Apparence. Run alone with --plain-name 'visuel'.
  testWidgets('Breeze 2.4, visuel', (tester) async {
    const covers = <(String, int, int?)>[
      // name, sleeve, mark (a moon on the sleeve)
      ('warm', 0xFFE8562A, 0xFFFFC04A),
      ('cold', 0xFF1F6FD6, 0xFF7FE0E8),
      // A white sleeve with pale grey marks: no colour to give.
      ('near-white', 0xFFF6F3EE, null),
      // A black sleeve with a small deep red moon.
      ('near-black', 0xFF0B0B0E, 0xFF9E1B2A),
    ];
    const formats = <(String, Size, EdgeInsets)>[
      ('phone', Size(390, 844), EdgeInsets.only(top: 44, bottom: 24)),
      ('fold', Size(673, 841), EdgeInsets.only(top: 32, bottom: 20)),
    ];
    final coverSongs = <String, Map<String, dynamic>>{};
    await tester.runAsync(() async {
      for (final (name, sleeve, mark) in covers) {
        final art = '${directory.path}/visuel-$name.png';
        await File(art).writeAsBytes(await _sleeve(sleeve, mark));
        coverSongs[name] = {
          ...songs.first,
          'id': 'local_visuel_$name',
          'ytid': 'local_visuel_$name',
          'title': switch (name) {
            'warm' => 'Golden Hour',
            'cold' => 'Northern Lines',
            'near-white' => 'Paper Snow',
            _ => 'Ink & Rain',
          },
          'artworkPath': art,
        };
      }
    });

    ondeaArtworkColorsOn.value = true;
    addTearDown(() => ondeaArtworkColorsOn.value = false);
    const only = String.fromEnvironment('ONGAKU_SHOTS_ONLY');

    for (final (format, size, padding) in formats) {
      if (only.isNotEmpty && only != format) continue;
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding = FakeViewPadding(
        top: padding.top * 3,
        bottom: padding.bottom * 3,
      );
      addTearDown(tester.view.reset);
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        themes.themeMode = mode;
        themes.brightness = mode == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light;
        await tester.runAsync(() async {
          await audioHandler.addPlaylistToQueue(songs, replace: true);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await tester.pumpWidget(
            OndeaArtworkTheme(
              builder: (context, _) => _App(key: _rootKey, mode: mode),
            ),
          );
          await _settle(tester);

          for (final (name, _, _) in covers) {
            final prefix = '$format-${mode.name}-$name';
            audioHandler.mediaItem.add(mapToMediaItem(coverSongs[name]!));
            // The cover is read, stays, then the theme fades to it.
            await Future<void>.delayed(const Duration(milliseconds: 1400));
            await _settle(tester, frames: 14);

            NavigationManager.router.go('/home');
            await _settle(tester);
            await _capture(tester, '$prefix-home');
            NavigationManager.router.go('/library');
            await _settle(tester);
            await _capture(tester, '$prefix-library');

            NavigationManager.router.go('/home');
            await _settle(tester);
            final context = tester.element(find.byType(OngakuShell));
            // ignore: unawaited_futures
            openOngakuNowPlaying(context);
            await _settle(tester, frames: 20);
            await _capture(tester, '$prefix-player');
            Navigator.of(context, rootNavigator: true).pop();
            await _settle(tester);

            if (format == 'phone' && (name == 'warm' || name == 'cold')) {
              NavigationManager.router.go('/settings/section/appearance');
              await _settle(tester);
              await _capture(tester, '$prefix-apparence');
              NavigationManager.router.go('/explore');
              await _settle(tester);
              await _capture(tester, '$prefix-explore');
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await _settle(tester, frames: 3);
        });
      }
    }
  }, skip: !_enabled);

  // Breeze 2.5: run alone with --plain-name 'Breeze 2.5, sauvegarde'.
  testWidgets('Breeze 2.5, sauvegarde', (tester) async {
    const formats = <(String, Size, EdgeInsets)>[
      ('phone', Size(390, 844), EdgeInsets.only(top: 44, bottom: 24)),
      ('fold', Size(673, 841), EdgeInsets.only(top: 32, bottom: 20)),
    ];
    final folder = FakeFolder();
    for (final day in [3, 10]) {
      folder.files['breeze-auto-2026-12-${day.toString().padLeft(2, '0')}-2105.breeze'] =
          Uint8List(2400000);
    }
    breezeAutoBackupAvailable = () => true;
    BreezeAutoBackup.memoryOnly = true;
    BreezeAutoBackup.folderFor = (_) => folder;
    BreezeGuestSession.memoryOnly = true;
    BreezeGuestSession.clock = () => DateTime(2026, 12, 10, 20);
    addTearDown(() async {
      await BreezeAutoBackup.resetForTests();
      await BreezeGuestSession.resetForTests();
      breezeAutoBackupAvailable = () => false;
    });
    const only = String.fromEnvironment('ONGAKU_SHOTS_ONLY');

    for (final (format, size, padding) in formats) {
      if (only.isNotEmpty && only != format) continue;
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      tester.view.padding = FakeViewPadding(
        top: padding.top * 3,
        bottom: padding.bottom * 3,
      );
      addTearDown(tester.view.reset);
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        themes.themeMode = mode;
        themes.brightness = mode == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light;
        final prefix = '$format-${mode.name}';
        await tester.runAsync(() async {
          folder.folderState = BackupFolderState.ok;
          BreezeAutoBackup.config.value = AutoBackupConfig(
            enabled: true,
            tree: 'content://tree/drive',
            folderLabel: 'Sauvegardes Breeze',
            lastAt: DateTime(2026, 12, 10, 21, 5),
            lastSize: 2400000,
            written: folder.files.keys.toList(),
          );
          await audioHandler.addPlaylistToQueue(songs, replace: true);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          audioHandler.mediaItem.add(mapToMediaItem(songs.first));
          await tester.pumpWidget(_App(key: _rootKey, mode: mode));
          await _settle(tester);

          // The backup page, then its automatic section.
          NavigationManager.router.go(ondeaBackupPath);
          await _settle(tester);
          await _capture(tester, '$prefix-backup');
          await tester.ensureVisible(
            find.byKey(const ValueKey('breeze-auto-now')),
          );
          await _settle(tester);
          await _capture(tester, '$prefix-backup-auto');
          if (format == 'phone') {
            // The folder is gone: a quiet notice, the switch stays on.
            folder.folderState = BackupFolderState.missing;
            await BreezeAutoBackup.run();
            await _settle(tester);
            final notice = find.byKey(
              const ValueKey('breeze-auto-unreachable'),
            );
            expect(notice, findsOneWidget);
            await tester.ensureVisible(notice);
            await tester.drag(
              find.byType(CustomScrollView).last,
              const Offset(0, 120),
            );
            await _settle(tester);
            await _capture(tester, '$prefix-backup-unreachable');
            folder.folderState = BackupFolderState.ok;
          }

          // Guest mode: Home's title and the player show « Invité ».
          await BreezeGuestSession.enter(chosen: GuestLength.sixHours);
          NavigationManager.router.go('/home');
          await _settle(tester);
          await _capture(tester, '$prefix-home-guest');
          await tester.tap(find.byKey(const ValueKey('breeze-guest-chip')));
          await _settle(tester, frames: 15);
          await _capture(tester, '$prefix-guest-sheet');
          final context = tester.element(find.byType(OngakuShell));
          Navigator.of(context, rootNavigator: true).pop();
          await _settle(tester);
          // ignore: unawaited_futures
          openOngakuNowPlaying(context);
          await _settle(tester, frames: 20);
          await _capture(tester, '$prefix-player-guest');
          Navigator.of(context, rootNavigator: true).pop();
          await _settle(tester);
          await BreezeGuestSession.exit();
          if (format == 'phone') {
            NavigationManager.router.go('/settings/section/playback');
            await _settle(tester);
            await tester.ensureVisible(
              find.byKey(const ValueKey('breeze-guest-row')),
            );
            await _settle(tester);
            await _capture(tester, '$prefix-settings-guest-row');
            await tester.tap(find.byKey(const ValueKey('breeze-guest-row')));
            await _settle(tester, frames: 15);
            await _capture(tester, '$prefix-guest-sheet-off');
            Navigator.of(context, rootNavigator: true).pop();
            await _settle(tester);
          }
          await tester.pumpWidget(const SizedBox.shrink());
          await _settle(tester, frames: 3);
        });
      }
    }
  }, skip: !_enabled);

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
      // Captures for Orikami: no « DEBUG » ribbon.
      WidgetsApp.debugAllowBannerOverride = false;
      addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
      await tester.pumpWidget(const RepaintBoundary(child: Musify()));
      await _settle(tester);
      NavigationManager.router.go('/settings');
      await _settle(tester);
      await _capture(tester, 'theme-start');
      // Breeze 2.3: the root is a grid of cards; « Clair ou sombre » sits
      // in the Apparence section.
      NavigationManager.router.go('/settings/section/appearance');
      await _settle(tester);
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
      // The sponsor section at the bottom of « À propos et aide ».
      NavigationManager.router.go('/settings/section/about');
      await _settle(tester);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
      await _settle(tester);
      await _capture(tester, 'settings-bottom');
      // Breeze 3.0.2: « À propos et aide » is one page; the old link
      // leads there. Top, middle, bottom.
      NavigationManager.router.go('/settings');
      await _settle(tester);
      NavigationManager.router.go('/settings/about');
      await _settle(tester);
      await _capture(tester, 'about');
      final page = find.byType(Scrollable).hitTestable().first;
      await tester.drag(page, const Offset(0, -400));
      await _settle(tester);
      await _capture(tester, 'about-middle');
      await tester.drag(page, const Offset(0, -6000));
      await _settle(tester);
      await _capture(tester, 'about-bottom');
      // The open Fold: the page in the right pane, top and bottom.
      tester.view.physicalSize = const Size(1180, 824) * 3;
      NavigationManager.router.go('/settings');
      await _settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('ondea-settings-category-about')),
      );
      await _settle(tester);
      await _capture(tester, 'about-two-panes');
      await tester.drag(
        find.descendant(
          of: find.byKey(const ValueKey('ondea-settings-pane-rows')),
          matching: find.byType(Scrollable),
        ),
        const Offset(0, -6000),
      );
      await _settle(tester);
      await _capture(tester, 'about-two-panes-bottom');
      tester.view.physicalSize = const Size(390, 844) * 3;
      NavigationManager.router.go('/settings/section/about');
      await _settle(tester);
      // Breeze 3.0.2: « Quoi de neuf » from « À propos et aide ».
      await tester.tap(find.text('Quoi de neuf'));
      await _settle(tester);
      await _capture(tester, 'about-whats-new');
      Navigator.of(
        tester.element(find.text('Quoi de neuf').first),
        rootNavigator: true,
      ).pop();
      await _settle(tester);
      NavigationManager.router.go('/settings/section/about');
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
        debugShowCheckedModeBanner: false,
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
      // A little into the song: a lyric line is lit, the bar has moved.
      'updatePosition': 13 * 1000 * 1000,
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

/// Breeze 2.4: a plain sleeve with soft marks, and a moon in [mark] over
/// about a twelfth of it when given.
Future<Uint8List> _sleeve(int sleeve, int? mark) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(400, 400);
  final back = Color(sleeve);
  final light = back.computeLuminance() > 0.5;
  canvas
    ..drawRect(Offset.zero & size, Paint()..color = back)
    ..drawCircle(
      const Offset(110, 300),
      120,
      Paint()
        ..color = (light ? Colors.black : Colors.white).withValues(alpha: 0.06),
    )
    ..drawRect(
      const Rect.fromLTWH(40, 40, 120, 6),
      Paint()
        ..color = (light ? Colors.black : Colors.white).withValues(alpha: 0.18),
    );
  if (mark != null) {
    canvas.drawCircle(const Offset(280, 140), 66, Paint()..color = Color(mark));
  }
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

/// Breeze 2.3: an album-like cover drawn for the captures (sky, sun and
/// hills; neon stripes; soft blobs), different for each [i].
Future<Uint8List> _shotCover(int i) async {
  final random = math.Random(i * 7919 + 3);
  const palettes = [
    [0xFFFF7E5F, 0xFFFEB47B, 0xFF2B1055],
    [0xFF0F2027, 0xFF2C5364, 0xFF00D2FF],
    [0xFF8E2DE2, 0xFF4A00E0, 0xFFFF6FD8],
    [0xFF11998E, 0xFF38EF7D, 0xFF0B3D2E],
    [0xFFF7971E, 0xFFFFD200, 0xFF5A1E00],
    [0xFF232526, 0xFF414345, 0xFFE94057],
    [0xFFFC466B, 0xFF3F5EFB, 0xFF1B1B3A],
    [0xFF00B4DB, 0xFF0083B0, 0xFFF0F2F0],
    [0xFFDA4453, 0xFF89216B, 0xFFFFC371],
  ];
  final p = palettes[i % palettes.length];
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const s = 400.0;
  final rect = Offset.zero & const Size(s, s);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(0, s), [
        Color(p[0]),
        Color(p[1]),
      ]),
  );
  switch (i % 3) {
    case 0: // Sun and hills.
      canvas.drawCircle(
        Offset(120 + random.nextDouble() * 160, 150),
        70,
        Paint()..color = Colors.white.withValues(alpha: 0.85),
      );
      for (var h = 0; h < 3; h++) {
        final path = Path()..moveTo(0, s);
        for (var x = 0.0; x <= s; x += 40) {
          path.lineTo(x, 250 + h * 40 + random.nextDouble() * 50);
        }
        path
          ..lineTo(s, s)
          ..close();
        canvas.drawPath(
          path,
          Paint()..color = Color(p[2]).withValues(alpha: 0.55 + h * 0.15),
        );
      }
    case 1: // Neon stripes.
      for (var k = 0; k < 7; k++) {
        canvas.drawLine(
          Offset(-40, 40 + k * 60.0),
          Offset(s + 40, k * 60.0 - 40),
          Paint()
            ..color = Color(p[k.isEven ? 2 : 1]).withValues(alpha: 0.7)
            ..strokeWidth = 10 + random.nextDouble() * 16
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
      }
    default: // Soft blobs, like a photo out of focus.
      for (var k = 0; k < 6; k++) {
        canvas.drawCircle(
          Offset(random.nextDouble() * s, random.nextDouble() * s),
          50 + random.nextDouble() * 90,
          Paint()
            ..color = Color(p[k % 3]).withValues(alpha: 0.75)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30),
        );
      }
  }
  final image = await recorder.endRecording().toImage(400, 400);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

/// When each greeting of the boards shows (same order in both languages).
const _greetingCaptions = [
  'morning',
  'early morning',
  'morning',
  'lunch',
  'afternoon',
  'afternoon',
  'Friday',
  'Sunday',
  'after a long absence',
  'several days in a row',
  '21 June',
  'night',
];

/// Breeze 2.3: Home's title row (greeting, two round buttons) for the
/// greeting boards, in the title's style.
class _GreetingBoardRow extends StatelessWidget {
  const _GreetingBoardRow({
    required this.greeting,
    required this.scheme,
    required this.caption,
  });

  final Greeting greeting;
  final ColorScheme scheme;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final when = '$caption · ${greeting.kind.name}';
    return SizedBox(
      height: 74,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              when,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 11,
                color: scheme.onSurface.withValues(alpha: 0.45),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      greeting.text,
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: scheme.onSurface,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.1,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
                for (var k = 0; k < 2; k++) ...[
                  const SizedBox(width: 8),
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Breeze 2.3: YouTube Music moods and genres like the real ones, with
/// covers on every page, for the tile captures.
class _TileShotExplore extends _ShotExplore {
  static const _moods = [
    ('Automne', 0xFFE3C94A),
    ('Bonne humeur', 0xFF6BE05C),
    ('Calme', 0xFF3B5BDB),
    ('Concentration', 0xFFB06A5E),
    ('Énergie', 0xFFD4D63A),
    ('Entraînement', 0xFFE8923A),
    ('Gaming', 0xFF7A2E25),
    ('Fête', 0xFFD81B60),
    ('Détente', 0xFF2E7D32),
    ('Romance', 0xFFC2185B),
    ('Sommeil', 0xFF283593),
    ('Voyage', 0xFF00897B),
  ];
  static const _genres = [
    ('Pop', 0xFF8E24AA),
    ('Rock', 0xFF8E0E00),
    ('Jazz', 0xFF1E3A8A),
    ('Électro', 0xFF0072FF),
    ('Hip-hop', 0xFFFFB300),
    ('Classique', 0xFF7F1D1D),
  ];

  static List<ExploreItem> _covers(String key) => [
    for (var i = 0; i < 6; i++)
      ExploreItem(
        kind: ExploreKind.playlist,
        id: 'PLtile${key.hashCode.abs()}$i',
        title: '$key ${i + 1}',
        image:
            'https://lh3.googleusercontent.com/tile-$key-$i=w226-h226-l90-rj',
      ),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => [
    for (final (i, (title, color)) in _moods.indexed)
      ExploreCategory(
        title: title,
        params: 'ggMPOmood$i',
        color: color,
        group: 'Humeurs et moments',
      ),
    for (final (i, (title, color)) in _genres.indexed)
      ExploreCategory(
        title: title,
        params: 'ggMPOgenre$i',
        color: color,
        group: 'Genres',
      ),
  ];

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    ExploreSection(title: 'Playlists', items: _covers(params)),
  ];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [
    ExploreSection(title: query, items: _covers(query)),
  ];
}

/// Breeze 2.4: a MusicBrainz that knows the credits of the first song.
MockClient _fakeMusicBrainz() {
  Map<String, Object?> artist(String type, String name, [List? attributes]) => {
    'type': type,
    'target-type': 'artist',
    'artist': {'name': name},
    'attributes': ?attributes,
  };
  return MockClient((request) async {
    final path = request.url.path;
    final Object body;
    const id = '11111111-2222-3333-4444-555555555555';
    const release = 'aaaaaaaa-2222-3333-4444-555555555555';
    if (path == '/ws/2/recording') {
      final title = RegExp('recording:"([^"]*)"')
          .firstMatch(request.url.queryParameters['query'] ?? '')
          ?.group(1);
      final artistName = RegExp('artist:"([^"]*)"')
          .firstMatch(request.url.queryParameters['query'] ?? '')
          ?.group(1);
      body = {
        'recordings': [
          {
            'id': id,
            'score': 100,
            'title': title,
            'length': 200000,
            'artist-credit': [
              {'name': artistName},
            ],
            'releases': [
              {
                'id': release,
                'title': 'Paper Lanterns',
                'status': 'Official',
                'date': '2024-04-12',
                'release-group': {'primary-type': 'Album'},
              },
            ],
          },
        ],
      };
    } else if (path.startsWith('/ws/2/recording/')) {
      body = {
        'id': id,
        'first-release-date': '2024-04-12',
        'artist-credit': [
          {'name': 'Hikari Ensemble'},
        ],
        'relations': [
          artist('producer', 'Mika Sato'),
          artist('vocal', 'Aiko Mori', ['lead vocals']),
          artist('instrument', 'Ken Ito', ['guitar']),
          artist('instrument', 'Rina Abe', ['piano']),
          {
            'type': 'performance',
            'target-type': 'work',
            'work': {
              'relations': [
                artist('composer', 'Yuki Tanaka'),
                artist('lyricist', 'Aiko Mori'),
              ],
            },
          },
        ],
      };
    } else {
      body = {
        'label-info': [
          {
            'label': {'name': 'Lantern Records'},
          },
        ],
      };
    }
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  });
}
