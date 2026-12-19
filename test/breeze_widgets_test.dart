// Breeze 2.3: the home screen widgets. The glass colours and their contrast
// rule, what the player sends to Android, the « Widgets » settings sheet,
// and the Android resources of the widget family (only views a widget may
// use, a description on every button, the same texts in both languages).

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/android/android_bridge.dart';
import 'package:musify/ongaku/android/widget_glass.dart';
import 'package:musify/ongaku/android/widget_settings.dart';
import 'package:musify/ongaku/android/widget_shortcuts.dart';
import 'package:musify/ongaku/l10n/widgets_strings.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:ongaku_android/ongaku_android.dart';
import 'package:xml/xml.dart';

const _res = 'packages/ongaku_android/android/src/main/res';
const _android = 'http://schemas.android.com/apk/res/android';

Color _c(int argb) => Color(argb);

/// Artworks of every kind: vivid, pale, dark, grey, white, black.
List<ArtworkPalette> _artworks() {
  final random = math.Random(23);
  Color any() => Color.fromARGB(
    255,
    random.nextInt(256),
    random.nextInt(256),
    random.nextInt(256),
  );
  return [
    ArtworkPalette.fallback,
    const ArtworkPalette([
      Color(0xFF000000),
      Color(0xFF000000),
      Color(0xFF000000),
      Color(0xFF000000),
    ]),
    const ArtworkPalette([
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
      Color(0xFFFFFFFF),
    ]),
    const ArtworkPalette([
      Color(0xFF808080),
      Color(0xFF7F7F7F),
      Color(0xFF909090),
      Color(0xFF707070),
    ]),
    const ArtworkPalette([
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFFFF00FF),
    ]),
    const ArtworkPalette([
      Color(0xFFFF0000),
      Color(0xFF0000FF),
      Color(0xFFFF8000),
      Color(0xFF8000FF),
    ]),
    for (var i = 0; i < 60; i++) ArtworkPalette([any(), any(), any(), any()]),
  ];
}

/// What a widget draws its texts and icons with, checked against the glass
/// over a white and over a black wallpaper.
void _expectReadable(WidgetGlassColors glass, String reason) {
  final surface = _c(glass.surface);
  for (final content in [glass.text, glass.textSecondary]) {
    expect(
      widgetWorstContrast(_c(content), surface, glass.surfaceAlpha),
      greaterThanOrEqualTo(widgetMinContrast),
      reason:
          '$reason: ${content.toRadixString(16)} on '
          '${glass.surface.toRadixString(16)} at ${glass.surfaceAlpha}',
    );
  }
  // The glyph of the play button against the button.
  expect(
    widgetContrast(_c(glass.onAccent), _c(glass.accent)),
    greaterThanOrEqualTo(widgetMinGlyphContrast),
    reason: '$reason: play glyph',
  );
  expect(glass.surface >>> 24, 0xFF, reason: '$reason: opaque surface');
  expect(glass.surfaceAlpha, inInclusiveRange(0, 255));
}

XmlDocument _xml(String path) =>
    XmlDocument.parse(File(path).readAsStringSync());

Map<String, String> _values(String folder, String file, String tag) {
  final document = _xml('$_res/$folder/$file');
  return {
    for (final node in document.findAllElements(tag))
      node.getAttribute('name')!: node.innerText,
  };
}

List<File> _layouts() =>
    Directory('$_res/layout')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.xml'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

void main() {
  group('glass colours', () {
    test('texts and icons keep a contrast of 4.5 over any wallpaper, for '
        'every theme, artwork, mode and transparency', () {
      for (final palette in OngakuPalette.values) {
        for (final oled in [false, true]) {
          for (var step = 0; step < widgetTransparencyAlphas.length; step++) {
            final themed = widgetStyle(
              palette: palette,
              mode: ThemeMode.system,
              accentSetting: ongakuAccent,
              oled: oled,
              transparency: step,
            );
            _expectReadable(themed.day, '${palette.name} day $step');
            _expectReadable(themed.night, '${palette.name} night $step');
            for (final artwork in _artworks()) {
              final tinted = widgetStyle(
                palette: palette,
                mode: ThemeMode.system,
                accentSetting: ongakuAccent,
                oled: oled,
                artwork: artwork,
                transparency: step,
              );
              _expectReadable(tinted.day, '${palette.name} art day $step');
              _expectReadable(tinted.night, '${palette.name} art night $step');
            }
          }
        }
      }
    });

    test('any accent picked in Couleur gives a readable play button', () {
      for (final accent in [
        const Color(0xFFFFFFFF),
        const Color(0xFF000000),
        const Color(0xFFFFEB3B),
        const Color(0xFF7F7F7F),
        const Color(0xFF00E676),
        const Color(0xFF1A237E),
        ongakuAccent,
      ]) {
        final style = widgetStyle(
          palette: OngakuPalette.ongaku,
          mode: ThemeMode.system,
          accentSetting: accent,
        );
        _expectReadable(style.day, 'accent $accent day');
        _expectReadable(style.night, 'accent $accent night');
        expect(style.day.accent, accent.toARGB32());
      }
    });

    test('the scrim rule: the glass gets more opaque only as far as the '
        'contrast needs', () {
      const white = Color(0xFFFFFFFF);
      // A mid grey under white text: even opaque it does not hold it.
      const grey = Color(0xFF808080);
      expect(widgetScrimAlpha(white, grey, 100), 255);
      // A near-black glass under white text: some transparency is fine,
      // and the answer is the first opacity that passes.
      const night = Color(0xFF14161D);
      final alpha = widgetScrimAlpha(white, night, 0);
      expect(alpha, inExclusiveRange(100, 200));
      expect(
        widgetWorstContrast(white, night, alpha),
        greaterThanOrEqualTo(4.5),
      );
      expect(widgetWorstContrast(white, night, alpha - 1), lessThan(4.5));
      // More opacity than needed is kept as asked.
      expect(widgetScrimAlpha(white, night, 240), 240);
      // Dark text on a white glass: the black wallpaper is the worst case.
      const ink = Color(0xFF0E0F14);
      final day = widgetScrimAlpha(ink, white, 0);
      expect(widgetWorstContrast(ink, white, day), greaterThanOrEqualTo(4.5));
      expect(
        widgetContrast(ink, widgetOver(white, day, const Color(0xFF000000))),
        lessThan(widgetContrast(ink, widgetOver(white, day, white))),
      );
    });

    test('contrast and blending follow WCAG and Android', () {
      const white = Color(0xFFFFFFFF);
      const black = Color(0xFF000000);
      expect(widgetContrast(white, black), closeTo(21, 0.001));
      expect(widgetContrast(white, white), closeTo(1, 0.001));
      expect(widgetLuminance(const Color(0xFF808080)), closeTo(0.2159, 0.001));
      // #777 on white is the classic 4.48 that just fails AA.
      expect(widgetContrast(const Color(0xFF777777), white), lessThan(4.5));
      expect(widgetOver(black, 128, white), const Color(0xFF7F7F7F));
      expect(widgetOver(black, 255, white), black);
      expect(widgetOver(black, 0, white), white);
    });

    test('« Transparence »: each step is at least as opaque as the one '
        'before, and the first really shows the wallpaper', () {
      for (final artwork in [null, ..._artworks().take(12)]) {
        final alphas = [
          for (var step = 0; step < 3; step++)
            widgetStyle(
              palette: OngakuPalette.ongaku,
              mode: ThemeMode.dark,
              accentSetting: ongakuAccent,
              artwork: artwork,
              transparency: step,
            ),
        ];
        for (final pick in [
          (WidgetStyle s) => s.day.surfaceAlpha,
          (WidgetStyle s) => s.night.surfaceAlpha,
        ]) {
          expect(pick(alphas[0]), lessThanOrEqualTo(pick(alphas[1])));
          expect(pick(alphas[1]), lessThanOrEqualTo(pick(alphas[2])));
          expect(pick(alphas[0]), lessThan(215));
          expect(pick(alphas[2]), greaterThanOrEqualTo(234));
        }
      }
      // Out of range: the nearest step, never a crash.
      expect(
        widgetStyle(
          palette: OngakuPalette.ongaku,
          mode: ThemeMode.dark,
          accentSetting: ongakuAccent,
          transparency: 9,
        ).night.surfaceAlpha,
        (0.92 * 255).round(),
      );
    });

    test('the theme when nothing plays: its accent, its night, Noir pur', () {
      for (final palette in OngakuPalette.values) {
        final style = widgetStyle(
          palette: palette,
          mode: ThemeMode.system,
          accentSetting: const Color(0xFF123456),
        );
        expect(
          style.day.accent,
          (palette.dayAccent ?? const Color(0xFF123456)).toARGB32(),
        );
        expect(
          style.night.accent,
          (palette.nightAccent ?? const Color(0xFF123456)).toARGB32(),
        );
        expect(style.day.text, palette.day.label.toARGB32());
        expect(style.night.text, palette.night.label.toARGB32());
        // A light glass by day, a dark one by night.
        expect(widgetLuminance(_c(style.day.surface)), greaterThan(0.8));
        expect(widgetLuminance(_c(style.night.surface)), lessThan(0.05));

        final oled = widgetStyle(
          palette: palette,
          mode: ThemeMode.system,
          accentSetting: ongakuAccent,
          oled: true,
        );
        expect(oled.night.surface, 0xFF000000, reason: 'Noir pur');
        expect(oled.day.surface, style.day.surface);
      }
      // The Breeze theme's glass is the in-app one: white, and the night's
      // card colour.
      final breeze = widgetStyle(
        palette: OngakuPalette.ongaku,
        mode: ThemeMode.system,
        accentSetting: ongakuAccent,
      );
      expect(breeze.day.surface, 0xFFFFFFFF);
      expect(
        breeze.night.surface,
        OngakuPalette.ongaku.night.grouped.toARGB32(),
      );
    });

    test('the artwork tints the glass: its colour, deep by night and pale '
        'by day; nearly black with Noir pur', () {
      const blue = ArtworkPalette([
        Color(0xFF0A1020),
        Color(0xFF1B3A8A),
        Color(0xFF2B57C6),
        Color(0xFF123060),
      ]);
      const red = ArtworkPalette([
        Color(0xFF200A0A),
        Color(0xFF8A1B1B),
        Color(0xFFC62B2B),
        Color(0xFF601212),
      ]);
      WidgetStyle of(ArtworkPalette art, {bool oled = false}) => widgetStyle(
        palette: OngakuPalette.ongaku,
        mode: ThemeMode.system,
        accentSetting: ongakuAccent,
        artwork: art,
        oled: oled,
      );
      final blueNight = HSLColor.fromColor(_c(of(blue).night.surface));
      final redNight = HSLColor.fromColor(_c(of(red).night.surface));
      expect(blueNight.hue, inInclusiveRange(200, 250));
      expect(redNight.hue % 360, anyOf(lessThan(20), greaterThan(340)));
      expect(blueNight.lightness, lessThan(0.2));
      expect(
        HSLColor.fromColor(_c(of(blue).day.surface)).lightness,
        greaterThan(0.85),
      );
      expect(of(blue).night.surface, isNot(of(red).night.surface));
      // The play button takes the text colour on a tinted glass, and its
      // glyph the glass colour.
      expect(of(blue).night.accent, of(blue).night.text);
      expect(of(blue).night.onAccent, of(blue).night.surface);
      // Noir pur keeps a hint of the colour, nearly black.
      final oled = HSLColor.fromColor(_c(of(blue, oled: true).night.surface));
      expect(oled.lightness, lessThan(0.07));
      expect(oled.hue, inInclusiveRange(200, 250));
    });

    test('« Clair ou sombre » goes to the widgets', () {
      String mode(ThemeMode mode) => widgetStyle(
        palette: OngakuPalette.ongaku,
        mode: mode,
        accentSetting: ongakuAccent,
      ).mode;
      expect(mode(ThemeMode.system), 'system');
      expect(mode(ThemeMode.light), 'light');
      expect(mode(ThemeMode.dark), 'dark');
    });

    test('the default colours of the Android resources are the default '
        "theme's", () {
      final colors = _values('values', 'breeze_widget_colors.xml', 'color');
      final style = widgetStyle(
        palette: OngakuPalette.ongaku,
        mode: ThemeMode.system,
        accentSetting: ongakuAccent,
      );
      String hex(int argb) =>
          '#${argb.toRadixString(16).padLeft(8, '0').toUpperCase()}';
      for (final (name, glass) in [
        ('day', style.day),
        ('night', style.night),
      ]) {
        expect(
          colors['breeze_w_surface_$name'],
          hex((glass.surface & 0x00FFFFFF) | (glass.surfaceAlpha << 24)),
          reason: 'surface $name',
        );
        expect(colors['breeze_w_text_$name'], hex(glass.text));
        expect(
          colors['breeze_w_text_secondary_$name'],
          hex(glass.textSecondary),
        );
        expect(colors['breeze_w_accent_$name'], hex(glass.accent));
        expect(colors['breeze_w_on_accent_$name'], hex(glass.onAccent));
      }
      // The square widget: white text over the artwork needs a scrim of
      // at least 54 % black (4.5 over a white artwork).
      int alpha(String name) =>
          int.parse(colors[name]!.substring(1, 3), radix: 16);
      const white = Color(0xFFFFFFFF);
      for (final name in ['breeze_w_scrim_bottom', 'breeze_w_scrim_middle']) {
        expect(
          widgetContrast(
            white,
            widgetOver(const Color(0xFF000000), alpha(name), white),
          ),
          greaterThanOrEqualTo(4.5),
          reason: name,
        );
      }
    });
  });

  group('what the player sends', () {
    final now = DateTime(2026, 12, 10, 21, 30);
    const item = MediaItem(
      id: 'a',
      title: 'Sakura Night',
      artist: 'Hikari Ensemble',
      duration: Duration(minutes: 3, seconds: 45),
    );
    PlaybackState state({
      bool playing = true,
      Duration position = const Duration(seconds: 42),
      Duration ago = Duration.zero,
      double speed = 1,
      AudioProcessingState processing = AudioProcessingState.ready,
    }) => PlaybackState(
      playing: playing,
      processingState: processing,
      updatePosition: position,
      updateTime: now.subtract(ago),
      speed: speed,
    );
    NowPlayingSnapshot snapshot({
      MediaItem? media = item,
      PlaybackState? playback,
      Map? song,
      bool resumable = false,
      WidgetStyle? style,
      DateTime? at,
    }) => breezeWidgetSnapshot(
      item: media,
      state: playback ?? state(),
      song: song,
      artPath: media == null ? '' : '/cache/a.jpg',
      liked: true,
      resumable: resumable,
      style: style,
      now: at ?? now,
    );

    test('a song playing: its texts, position, length and speed', () {
      final sent = snapshot(playback: state(ago: const Duration(seconds: 5)));
      expect(sent.hasItem, isTrue);
      expect(sent.title, 'Sakura Night');
      expect(sent.artist, 'Hikari Ensemble');
      expect(sent.playing, isTrue);
      expect(sent.active, isTrue);
      expect(sent.liked, isTrue);
      expect(sent.live, isFalse);
      // The position goes on from audio_service's update time.
      expect(sent.positionMs, 47000);
      expect(sent.durationMs, 225000);
      expect(sent.speed, 1);
      expect(sent.sentAtMs, now.millisecondsSinceEpoch);
      expect(sent.resumable, isFalse);
    });

    test('paused: the position stays; never past the end', () {
      expect(
        snapshot(
          playback: state(playing: false, ago: const Duration(minutes: 9)),
        ).positionMs,
        42000,
      );
      expect(
        snapshot(playback: state(ago: const Duration(minutes: 9))).positionMs,
        225000,
      );
      expect(
        snapshot(
          playback: state(
            position: const Duration(seconds: -3),
            playing: false,
          ),
        ).positionMs,
        0,
      );
    });

    test('a faster speed moves the position faster', () {
      final sent = snapshot(
        playback: state(speed: 1.5, ago: const Duration(seconds: 10)),
      );
      expect(sent.positionMs, 57000);
      expect(sent.speed, 1.5);
    });

    test('a radio has no position and no length', () {
      final sent = snapshot(song: {'isLive': true});
      expect(sent.live, isTrue);
      expect(sent.positionMs, 0);
      expect(sent.durationMs, 0);
      const station = MediaItem(
        id: 'r',
        title: 'FIP',
        extras: {'isLive': true},
      );
      expect(snapshot(media: station).live, isTrue);
    });

    test('nothing loaded: « Reprendre » only when a play would start '
        'something', () {
      final idle = snapshot(
        media: null,
        playback: state(playing: false, processing: AudioProcessingState.idle),
        resumable: true,
      );
      expect(idle.hasItem, isFalse);
      expect(idle.active, isFalse);
      expect(idle.resumable, isTrue);
      expect(idle.title, '');
      expect(snapshot(media: null).resumable, isFalse);
      // With a song loaded the play button is a plain play.
      expect(snapshot(resumable: true).resumable, isFalse);
    });

    test('the map Android reads: every key, colours as integers', () {
      final style = widgetStyle(
        palette: OngakuPalette.sakura,
        mode: ThemeMode.dark,
        accentSetting: ongakuAccent,
        artwork: ArtworkPalette.fallback,
      );
      final map = snapshot(style: style).toMap();
      expect(map.keys, {
        'hasItem',
        'title',
        'artist',
        'artPath',
        'playing',
        'liked',
        'live',
        'active',
        'resumable',
        'positionMs',
        'durationMs',
        'speed',
        'sentAtMs',
        'style',
      });
      final sent = map['style']! as Map<String, Object>;
      expect(sent['mode'], 'dark');
      for (final mode in ['day', 'night']) {
        final glass = sent[mode]! as Map<String, Object>;
        expect(glass.keys, {
          'surface',
          'surfaceAlpha',
          'text',
          'textSecondary',
          'accent',
          'onAccent',
        });
        expect(glass.values, everyElement(isA<int>()));
      }
      // The channel's codec takes it (integers, strings, booleans, maps).
      expect(jsonDecode(jsonEncode(map)), isA<Map>());
      // No style: the widgets keep the colours they have.
      expect(snapshot().toMap().containsKey('style'), isFalse);
    });

    test('a redraw only when something changed: not for the same state a '
        'moment later, but for a seek, a pause, a like or new colours', () {
      final first = snapshot();
      final later = now.add(const Duration(seconds: 30));
      // Thirty seconds on, the song is where it should be: nothing to send.
      final same = snapshot(at: later);
      expect(same.positionMs, 72000);
      expect(first.showsSameAs(same), isTrue);
      // A seek to 2:00.
      final seek = snapshot(
        playback: state(position: const Duration(minutes: 2)),
        at: later,
      );
      expect(first.showsSameAs(seek), isFalse);
      // Paused where it was.
      final paused = snapshot(
        playback: state(playing: false, position: const Duration(seconds: 72)),
        at: later,
      );
      expect(first.showsSameAs(paused), isFalse);
      // Another song.
      const other = MediaItem(id: 'b', title: 'Other', artist: 'Someone');
      expect(first.showsSameAs(snapshot(media: other)), isFalse);
      // New colours (the theme, or the artwork's tint).
      final styled = snapshot(
        style: widgetStyle(
          palette: OngakuPalette.ai,
          mode: ThemeMode.system,
          accentSetting: ongakuAccent,
        ),
      );
      expect(first.showsSameAs(styled), isFalse);
      // A paused song does not move, however long.
      final pausedLater = snapshot(
        playback: state(playing: false, position: const Duration(seconds: 72)),
        at: later.add(const Duration(hours: 2)),
      );
      expect(paused.showsSameAs(pausedLater), isTrue);
    });

    test('where the song is, from a snapshot', () {
      final playing = snapshot();
      expect(playing.positionAt(now.millisecondsSinceEpoch + 8000), 50000);
      expect(playing.positionAt(now.millisecondsSinceEpoch - 8000), 42000);
      final paused = snapshot(playback: state(playing: false));
      expect(paused.positionAt(now.millisecondsSinceEpoch + 8000), 42000);
    });
  });

  group('« Raccourcis »', () {
    test('the chips ask for what the app knows', () {
      expect(
        BreezeWidgetShortcut.fromAction('mix'),
        BreezeWidgetShortcut.dailyMix,
      );
      expect(
        BreezeWidgetShortcut.fromAction('favorites'),
        BreezeWidgetShortcut.favorites,
      );
      expect(
        BreezeWidgetShortcut.fromAction('offlineRadio'),
        BreezeWidgetShortcut.offlineRadio,
      );
      expect(BreezeWidgetShortcut.fromAction('play'), isNull);
      expect(BreezeWidgetShortcut.fromAction(null), isNull);
      expect(BreezeWidgetShortcut.fromAction('rm -rf'), isNull);
      // The names the Kotlin widget stores (WidgetLaunchActivity).
      final kotlin = File(
        'packages/ongaku_android/android/src/main/kotlin/dev/orikami/breeze/'
        'platform/NowPlayingWidgets.kt',
      ).readAsStringSync();
      for (final shortcut in BreezeWidgetShortcut.values) {
        expect(
          kotlin,
          contains('= "${shortcut.action}"'),
          reason: shortcut.name,
        );
      }
    });

    test('an unknown action is not a shortcut', () async {
      expect(await breezeRunWidgetShortcut('play'), isFalse);
      expect(await breezeRunWidgetShortcut(''), isFalse);
    });

    test('« Favoris »: the liked songs once each, no radios, no broken '
        'entries', () {
      final songs = breezeWidgetFavorites([
        {'ytid': 'a', 'title': 'A'},
        {'ytid': 'a', 'title': 'A again'},
        {'ytid': 'r', 'title': 'Radio', 'isLive': true},
        {'title': 'no id'},
        'not a song',
        null,
        {'ytid': 'b', 'title': 'B'},
      ]);
      expect([for (final song in songs) song['ytid']], ['a', 'b']);
    });
  });

  group('« Widgets » in Paramètres > Apparence', () {
    // In memory: a write to a file started inside testWidgets (a fake
    // clock) would never end, and neither would Hive.close().
    setUpAll(() async {
      await Hive.openBox('settings', bytes: Uint8List(0));
    });

    tearDownAll(Hive.close);

    for (final locale in const [Locale('fr'), Locale('en')]) {
      testWidgets('${locale.languageCode}: the artwork tint and the three '
          'steps of transparency, applied and saved at once', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        setBreezeWidgetTint(true);
        setBreezeWidgetTransparency(widgetDefaultTransparency);

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: const [Locale('fr'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: const Scaffold(
              body: SingleChildScrollView(child: BreezeWidgetSettingsSheet()),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final strings = WidgetsStrings.forLanguage(locale.languageCode);
        expect(find.text(strings.title), findsOneWidget);
        expect(find.text(strings.artworkTint), findsOneWidget);
        expect(find.text(strings.transparency), findsOneWidget);
        for (var step = 0; step < 3; step++) {
          expect(find.text(strings.transparencyStep(step)), findsOneWidget);
        }
        // The step in use carries the check mark.
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);

        await tester.tap(find.byType(Switch));
        await tester.pump();
        expect(breezeWidgetTint.value, isFalse);
        expect(Hive.box('settings').get('breezeWidgetTint'), isFalse);

        await tester.tap(
          find.byKey(const ValueKey('breeze-widget-transparency-0')),
        );
        await tester.pump();
        expect(breezeWidgetTransparency.value, 0);
        expect(Hive.box('settings').get('breezeWidgetTransparency'), 0);
        await tester.tap(
          find.byKey(const ValueKey('breeze-widget-transparency-2')),
        );
        await tester.pump();
        expect(breezeWidgetTransparency.value, 2);
        expect(tester.takeException(), isNull);

        setBreezeWidgetTint(true);
        setBreezeWidgetTransparency(widgetDefaultTransparency);
      });
    }

    test('a step out of range is brought back', () {
      setBreezeWidgetTransparency(7);
      expect(breezeWidgetTransparency.value, 2);
      setBreezeWidgetTransparency(-1);
      expect(breezeWidgetTransparency.value, 0);
      setBreezeWidgetTransparency(widgetDefaultTransparency);
    });

    test('short texts, both languages', () {
      for (final code in ['fr', 'en']) {
        final strings = WidgetsStrings.forLanguage(code);
        expect(strings.title.split(' ').length, lessThanOrEqualTo(3));
        expect(strings.artworkTint.split(' ').length, lessThanOrEqualTo(4));
        expect(strings.terms, contains('widget'));
      }
    });
  });

  group('Android resources of the widgets', () {
    // What a widget's layout may hold (RemoteViews): nothing else inflates
    // on a home screen.
    const allowed = {
      'FrameLayout',
      'LinearLayout',
      'RelativeLayout',
      'GridLayout',
      'TextView',
      'ImageView',
      'ImageButton',
      'Button',
      'ProgressBar',
      'Chronometer',
      'include',
      'merge',
    };

    test('layouts use only views a widget may use', () {
      final layouts = _layouts();
      expect(layouts.length, greaterThanOrEqualTo(9));
      for (final file in layouts) {
        for (final element in _xml(file.path).descendantElements) {
          expect(allowed, contains(element.name.local), reason: file.path);
        }
      }
    });

    test('every button says what it does (TalkBack), decorations are '
        'silent, sizes are in dp and sp', () {
      // What NowPlayingWidgets.kt makes clickable.
      const buttons = {
        'breeze_w_art_box',
        'breeze_w_play',
        'breeze_w_next',
        'breeze_w_previous',
        'breeze_w_like',
        'breeze_w_chip_mix',
        'breeze_w_chip_favorites',
        'breeze_w_chip_offline',
        'breeze_w_chip_resume',
      };
      final seen = <String>{};
      for (final file in _layouts()) {
        for (final element in _xml(file.path).descendantElements) {
          final id = element
              .getAttribute('id', namespace: _android)
              ?.replaceFirst('@+id/', '');
          final description = element.getAttribute(
            'contentDescription',
            namespace: _android,
          );
          final silent =
              element.getAttribute(
                'importantForAccessibility',
                namespace: _android,
              ) ==
              'no';
          final tag = element.name.local;
          if (buttons.contains(id)) {
            seen.add(id!);
            expect(
              description,
              startsWith('@string/'),
              reason: '${file.path} $id',
            );
          } else if (tag == 'ImageButton') {
            fail('${file.path}: an ImageButton without a known id ($id)');
          } else if (tag == 'ImageView' || tag == 'ProgressBar') {
            expect(silent, isTrue, reason: '${file.path} $id is decoration');
          }
          for (final attribute in element.attributes) {
            final value = attribute.value;
            if (attribute.name.local == 'textSize') {
              expect(value, startsWith('@dimen/'), reason: file.path);
            } else if (RegExp(r'^\d+(\.\d+)?(px|pt|mm|in)$').hasMatch(value)) {
              fail('${file.path}: ${attribute.name.local}="$value"');
            }
            // Left / right would break right-to-left languages.
            expect(
              attribute.name.local,
              isNot(matches(RegExp('(Left|Right)'))),
              reason: '${file.path}: use Start / End',
            );
          }
        }
      }
      expect(seen, buttons);
    });

    test('text sizes are in sp, and small enough for the pill at the '
        'largest font the widgets follow', () {
      final dimens = _values('values', 'breeze_widget_dimens.xml', 'dimen');
      final sizes = {
        for (final entry in dimens.entries)
          if (entry.key.startsWith('breeze_w_text_')) entry.key: entry.value,
      };
      expect(sizes, isNotEmpty);
      for (final entry in sizes.entries) {
        expect(entry.value, endsWith('sp'), reason: entry.key);
      }
      double sp(String name) =>
          double.parse(dimens[name]!.replaceAll('sp', ''));
      // The cap of WidgetLogic.MAX_FONT_SCALE (1.3): title and artist,
      // lines of 1.2, 2dp apart, in the 48dp the pill has for them.
      final lines =
          (sp('breeze_w_text_title') + sp('breeze_w_text_body')) * 1.3 * 1.2 +
          2;
      expect(lines, lessThanOrEqualTo(48));
      final tall = _values(
        'values-h480dp',
        'breeze_widget_dimens.xml',
        'dimen',
      );
      expect(tall['breeze_w_pill_height'], '64dp');
      expect(tall['breeze_w_pill_art'], '48dp');
    });

    test('the ids the Kotlin code sets exist in the layouts it draws', () {
      final kotlin = File(
        'packages/ongaku_android/android/src/main/kotlin/dev/orikami/breeze/'
        'platform/NowPlayingWidgets.kt',
      ).readAsStringSync();
      final used = {
        for (final match in RegExp(r'R\.id\.(\w+)').allMatches(kotlin))
          match.group(1)!,
      };
      expect(used.length, greaterThan(25));

      Set<String> idsOf(String layout, [Set<String>? visited]) {
        visited ??= {};
        if (!visited.add(layout)) return {};
        final ids = <String>{};
        for (final element in _xml(
          '$_res/layout/$layout.xml',
        ).descendantElements) {
          final id = element.getAttribute('id', namespace: _android);
          if (id != null && id.startsWith('@+id/')) ids.add(id.substring(5));
          if (element.name.local == 'include') {
            ids.addAll(
              idsOf(element.getAttribute('layout')!.substring(8), visited),
            );
          }
        }
        return ids;
      }

      final all = <String>{};
      final byLayout = <String, Set<String>>{};
      for (final name in [
        'breeze_widget_pill',
        'breeze_widget_square',
        'breeze_widget_low',
        'breeze_widget_wide',
        'breeze_widget_tall',
        'breeze_widget_shortcuts_row',
        'breeze_widget_shortcuts_grid',
      ]) {
        expect(kotlin, contains('R.layout.$name'), reason: name);
        byLayout[name] = idsOf(name);
        all.addAll(byLayout[name]!);
      }
      expect(all.containsAll(used), isTrue, reason: '${used.difference(all)}');
      // Every layout has the three glass layers.
      for (final entry in byLayout.entries) {
        expect(
          entry.value,
          containsAll(['breeze_w_fill', 'breeze_w_sheen', 'breeze_w_rim']),
          reason: entry.key,
        );
      }
      // What each kind of layout is asked to set.
      const player = {
        'breeze_w_art',
        'breeze_w_art_box',
        'breeze_w_logo',
        'breeze_w_logo_tile',
        'breeze_w_logo_glyph',
        'breeze_w_title',
        'breeze_w_artist',
        'breeze_w_texts',
        'breeze_w_play',
        'breeze_w_play_bg',
        'breeze_w_play_icon',
      };
      const skips = {'breeze_w_next', 'breeze_w_previous'};
      const times = {
        'breeze_w_times',
        'breeze_w_elapsed',
        'breeze_w_elapsed_still',
        'breeze_w_live',
        'breeze_w_duration',
        'breeze_w_progress',
        'breeze_w_brand',
      };
      expect(
        byLayout['breeze_widget_pill'],
        containsAll({...player, ...skips}),
      );
      expect(
        byLayout['breeze_widget_square'],
        containsAll({...player, 'breeze_w_scrim'}),
      );
      expect(
        byLayout['breeze_widget_low'],
        containsAll({...player, ...skips, 'breeze_w_like'}),
      );
      for (final name in ['breeze_widget_wide', 'breeze_widget_tall']) {
        expect(
          byLayout[name],
          containsAll({...player, ...skips, ...times, 'breeze_w_like'}),
          reason: name,
        );
      }
      for (final name in [
        'breeze_widget_shortcuts_row',
        'breeze_widget_shortcuts_grid',
      ]) {
        for (final chip in ['mix', 'favorites', 'offline', 'resume']) {
          expect(
            byLayout[name],
            containsAll({
              'breeze_w_chip_$chip',
              'breeze_w_chip_${chip}_bg',
              'breeze_w_chip_${chip}_icon',
              'breeze_w_chip_${chip}_label',
            }),
            reason: '$name $chip',
          );
        }
      }
    });

    test('the same texts in English and French; French says « vous »', () {
      final en = _values('values', 'ongaku_android_strings.xml', 'string');
      final fr = _values('values-fr', 'ongaku_android_strings.xml', 'string');
      expect(fr.keys.toSet(), en.keys.toSet()..remove('ongaku_widget_name'));
      expect(fr['breeze_w_name_compact'], 'Breeze · Lecteur compact');
      expect(fr['breeze_w_name_player'], 'Breeze · Lecteur');
      expect(fr['breeze_w_name_shortcuts'], 'Breeze · Raccourcis');
      expect(fr['breeze_w_sc_mix'], 'Mix du jour');
      expect(fr['breeze_w_sc_favorites'], 'Favoris');
      expect(fr['breeze_w_sc_offline_long'], 'Radio hors ligne');
      expect(fr['breeze_w_resume'], 'Reprendre');
      expect(fr['breeze_w_open'], 'Ouvrir Breeze');
      final tu = RegExp(
        r"\b(tu|toi|ton|ta|tes|te)\b|\bt'",
        caseSensitive: false,
      );
      for (final entry in fr.entries) {
        expect(tu.hasMatch(entry.value), isFalse, reason: entry.key);
      }
      // Every string a layout, the manifest or the code uses exists.
      final sources = [
        for (final file in _layouts()) file.readAsStringSync(),
        File('packages/ongaku_android/android/src/main/AndroidManifest.xml')
            .readAsStringSync(),
        for (final file in Directory('$_res/xml').listSync().whereType<File>())
          file.readAsStringSync(),
        for (final file in Directory(
          'packages/ongaku_android/android/src/main/kotlin',
        ).listSync(recursive: true).whereType<File>())
          file.readAsStringSync(),
      ].join('\n');
      final used = {
        for (final match in RegExp(
          r'(?:@string/|R\.string\.)(\w+)',
        ).allMatches(sources))
          match.group(1)!,
        // Breeze 3.1: one string is read by its name, by the audio_service
        // fork (the line of the early foreground notification).
        RegExp(r'TITLE_RESOURCE = "(\w+)"')
            .firstMatch(
              File(
                'packages/audio_service/android/src/main/java/com/ryanheise/'
                'audioservice/BreezeEarlyStart.java',
              ).readAsStringSync(),
            )!
            .group(1)!,
      };
      expect(
        en.keys.toSet().containsAll(used),
        isTrue,
        reason: '${used.difference(en.keys.toSet())}',
      );
      expect(
        used.containsAll(en.keys),
        isTrue,
        reason: 'unused: ${en.keys.toSet().difference(used)}',
      );
    });

    test('the three widgets are declared: never on a timer, a preview, a '
        'description, the 2.0 classes kept', () {
      final manifest = _xml(
        'packages/ongaku_android/android/src/main/AndroidManifest.xml',
      );
      final receivers = {
        for (final receiver in manifest.findAllElements('receiver'))
          receiver.getAttribute('name', namespace: _android)!: receiver,
      };
      const providers = {
        'dev.orikami.breeze.platform.NowPlayingWidgetSmall':
            'breeze_widget_compact_info',
        'dev.orikami.breeze.platform.NowPlayingWidgetLarge':
            'breeze_widget_player_info',
        'dev.orikami.breeze.platform.ShortcutsWidget':
            'breeze_widget_shortcuts_info',
      };
      for (final entry in providers.entries) {
        final receiver = receivers[entry.key];
        expect(receiver, isNotNull, reason: entry.key);
        expect(
          receiver!.getAttribute('exported', namespace: _android),
          'false',
        );
        expect(
          receiver.getAttribute('label', namespace: _android),
          startsWith('@string/breeze_w_name_'),
        );
        final meta = receiver.findElements('meta-data').single;
        expect(
          meta.getAttribute('resource', namespace: _android),
          '@xml/${entry.value}',
        );
        final info = _xml('$_res/xml/${entry.value}.xml').rootElement;
        String? attribute(String name) =>
            info.getAttribute(name, namespace: _android);
        expect(attribute('updatePeriodMillis'), '0', reason: entry.value);
        expect(attribute('description'), startsWith('@string/breeze_w_desc_'));
        expect(attribute('previewLayout'), attribute('initialLayout'));
        expect(attribute('targetCellWidth'), '4');
        final preview = attribute('previewImage')!
            .replaceFirst('@drawable/', '');
        expect(
          File('$_res/drawable-nodpi/$preview.webp').existsSync(),
          isTrue,
          reason: preview,
        );
        final layout = attribute('initialLayout')!.replaceFirst('@layout/', '');
        expect(File('$_res/layout/$layout.xml').existsSync(), isTrue);
      }
      // The chips' trampoline and the buttons' receiver stay private.
      // (Breeze 2.5: the other activity, BreezeLinkActivity, is exported on
      // purpose; test/breeze_routines_test.dart checks it.)
      final activity = manifest
          .findAllElements('activity')
          .where(
            (a) =>
                a.getAttribute('name', namespace: _android) ==
                'dev.orikami.breeze.platform.WidgetLaunchActivity',
          )
          .single;
      expect(activity.getAttribute('exported', namespace: _android), 'false');
      expect(
        receivers['dev.orikami.breeze.platform.MediaCommandReceiver']!
            .getAttribute('exported', namespace: _android),
        'false',
      );
    });

    test('nothing of the 2.0 widgets is left, and every drawable is used', () {
      final files = Directory(_res)
          .listSync(recursive: true)
          .whereType<File>()
          .map((f) => f.path)
          .toList();
      for (final path in files) {
        expect(path, isNot(contains('ongaku_widget_')), reason: path);
        expect(path, isNot(contains('ongaku_w_')), reason: path);
      }
      final everything = [
        for (final path in files)
          if (path.endsWith('.xml')) File(path).readAsStringSync(),
        File('packages/ongaku_android/android/src/main/AndroidManifest.xml')
            .readAsStringSync(),
        for (final file in Directory(
          'packages/ongaku_android/android/src/main/kotlin',
        ).listSync(recursive: true).whereType<File>())
          file.readAsStringSync(),
      ].join('\n');
      for (final path in files) {
        if (!path.contains('/drawable')) continue;
        final name = path.split('/').last.split('.').first;
        expect(
          everything.contains('@drawable/$name') ||
              everything.contains('R.drawable.$name'),
          isTrue,
          reason: '$name is not used',
        );
      }
    });
  });

  // For scripts/widget_mocks.py: the colours the mock-ups are drawn with,
  // from the same functions as the app (BREEZE_WIDGET_STYLES=<file>).
  test('styles for the mock-ups', () {
    final target = Platform.environment['BREEZE_WIDGET_STYLES'];
    if (target == null || target.isEmpty) return;
    const artworks = {
      'sakura': ArtworkPalette([
        Color(0xFF2A1030),
        Color(0xFF7A2A6E),
        Color(0xFFB03A78),
        Color(0xFF5B3FA0),
      ]),
      'ocean': ArtworkPalette([
        Color(0xFF081A2A),
        Color(0xFF0E5A78),
        Color(0xFF1A7FA0),
        Color(0xFF134060),
      ]),
      'amber': ArtworkPalette([
        Color(0xFF2A1808),
        Color(0xFF9A5A12),
        Color(0xFFC07A1A),
        Color(0xFF6A3A10),
      ]),
    };
    Map<String, Object> style({
      OngakuPalette palette = OngakuPalette.ongaku,
      ArtworkPalette? artwork,
      bool oled = false,
      int transparency = widgetDefaultTransparency,
    }) => widgetStyle(
      palette: palette,
      mode: ThemeMode.system,
      accentSetting: ongakuAccent,
      artwork: artwork,
      oled: oled,
      transparency: transparency,
    ).toMap();
    final styles = <String, Object>{
      for (final palette in OngakuPalette.values)
        'theme_${palette.name}': style(palette: palette),
      'theme_ongaku_oled': style(oled: true),
      for (final entry in artworks.entries)
        'art_${entry.key}': style(artwork: entry.value),
      for (var step = 0; step < 3; step++) ...{
        'art_sakura_t$step': style(
          artwork: artworks['sakura'],
          transparency: step,
        ),
        'theme_ongaku_t$step': style(transparency: step),
      },
      'art_sakura_oled': style(artwork: artworks['sakura'], oled: true),
    };
    File(target)
        .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(styles));
  });
}
