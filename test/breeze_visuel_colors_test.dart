// Breeze 2.4 « Couleurs de la pochette »: the app's theme follows the
// cover of the song playing, once per song, in one fade of a few steps.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/theme/artwork_palette.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/visuel/artwork_accent.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';
import 'package:musify/ongaku/visuel/artwork_theme.dart';
import 'package:musify/ongaku/widgets/glass.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _blue = Color(0xFF2456C8);
const _orange = Color(0xFFE8862A);
const _green = Color(0xFF2E9E4F);

ArtworkPalette _palette(Color? seed) =>
    ArtworkPalette(ArtworkPalette.fallback.colors, seed: seed);

/// A probe that counts its builds; [usesTheme] makes it depend on the
/// theme like most of the app does.
class _Probe extends StatelessWidget {
  const _Probe(this.onBuild, {this.usesTheme = true});

  final VoidCallback onBuild;
  final bool usesTheme;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return SizedBox(
      width: 10,
      height: 10,
      child: usesTheme
          ? ColoredBox(color: Theme.of(context).colorScheme.primary)
          : null,
    );
  }
}

void main() {
  late ValueNotifier<bool> enabled;
  late ValueNotifier<ArtworkPalette> source;
  var sourceAsked = 0;

  OndeaArtworkColors colorsFor({bool Function()? busy}) => OndeaArtworkColors(
    enabled: enabled,
    source: () {
      sourceAsked++;
      return source;
    },
    busy: busy ?? () => false,
  );

  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_visuel');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    enabled = ValueNotifier(true);
    source = ValueNotifier(_palette(null));
    sourceAsked = 0;
  });

  group('debounce', () {
    testWidgets('a new cover changes the seed once, after it has stayed', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      var notified = 0;
      colors.addListener(() => notified++);

      source.value = _palette(_blue);
      await tester.pump(const Duration(milliseconds: 600));
      expect(colors.seed, isNull);
      await tester.pump(const Duration(milliseconds: 150));
      expect(colors.seed, _blue);
      expect(notified, 1);
      expect(colors.changes, 1);
    });

    testWidgets('skipping through songs changes nothing until one stays', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      var notified = 0;
      colors.addListener(() => notified++);

      for (final seed in [_blue, _orange, _green, _blue, _orange]) {
        source.value = _palette(seed);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(notified, 0);
      await tester.pump(const Duration(milliseconds: 800));
      expect(colors.seed, _orange);
      expect(notified, 1);
    });

    testWidgets('waits for the finger to leave the screen, not for ever', (
      tester,
    ) async {
      var busy = true;
      final colors = colorsFor(busy: () => busy);
      addTearDown(colors.dispose);

      source.value = _palette(_blue);
      await tester.pump(const Duration(seconds: 2));
      expect(colors.seed, isNull);
      busy = false;
      await tester.pump(const Duration(milliseconds: 300));
      expect(colors.seed, _blue);

      busy = true;
      source.value = _palette(_orange);
      await tester.pump(const Duration(seconds: 7));
      expect(colors.seed, _orange);
    });

    testWidgets('the same colour again, or one much like it, is no change', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      source.value = _palette(_blue);
      await tester.pump(const Duration(seconds: 1));
      var notified = 0;
      colors.addListener(() => notified++);

      // The next song of the album: another file, the same cover.
      source.value = ArtworkPalette(const [
        Color(0xFF000001),
        Color(0xFF000002),
        Color(0xFF000003),
        Color(0xFF000004),
      ], seed: const Color(0xFF2658C4));
      await tester.pump(const Duration(seconds: 1));
      expect(notified, 0);
      expect(colors.seed, _blue);
    });

    testWidgets('a grey cover, or nothing playing: the theme\'s own accent', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      source.value = _palette(_blue);
      await tester.pump(const Duration(seconds: 1));
      expect(colors.seed, _blue);
      source.value = ArtworkPalette.fallback;
      await tester.pump(const Duration(seconds: 1));
      expect(colors.seed, isNull);
      expect(
        colors.accentFor(
          dark: true,
          neutrals: OngakuPalette.base.neutrals(true),
          own: const ArtworkAccent(ongakuAccent, Colors.white),
        ),
        isNull,
      );
    });

    testWidgets('off: the player is not listened to, nothing changes', (
      tester,
    ) async {
      enabled.value = false;
      final colors = colorsFor();
      addTearDown(colors.dispose);
      var notified = 0;
      colors.addListener(() => notified++);
      source.value = _palette(_blue);
      await tester.pump(const Duration(seconds: 2));
      expect(sourceAsked, 0);
      expect(notified, 0);
      expect(colors.seed, isNull);

      // Turned on in the settings: the colour comes at once.
      enabled.value = true;
      expect(colors.seed, _blue);
      expect(notified, 1);
      // Turned off: back to the theme's own at once.
      enabled.value = false;
      expect(colors.seed, isNull);
      expect(notified, 2);
      source.value = _palette(_orange);
      await tester.pump(const Duration(seconds: 2));
      expect(notified, 2);
    });
  });

  group('app theme', () {
    setUp(() {
      themes.themeMode = ThemeMode.dark;
      themes.brightness = Brightness.dark;
    });

    /// The app's root, as in main.dart: the scheme is built by
    /// [getOngakuColorScheme] with [colors] in place of the app's own.
    Widget app(
      OndeaArtworkColors colors, {
      required VoidCallback onRoot,
      required VoidCallback onThemed,
      required VoidCallback onPlain,
    }) {
      // The pages are the router's in the app: the same widgets from one
      // build of the root to the next.
      final home = Column(
        children: [
          _Probe(onThemed),
          _Probe(onPlain, usesTheme: false),
          const _AccentText(),
        ],
      );
      return OndeaArtworkTheme(
        colors: colors,
        builder: (context, themeAnimation) {
          onRoot();
          final scheme = getOngakuColorScheme(null, null, artwork: colors);
          return MaterialApp(
            themeMode: themes.themeMode,
            themeAnimationStyle: themeAnimation,
            theme: getOngakuTheme(scheme),
            darkTheme: getOngakuTheme(scheme),
            home: home,
          );
        },
      );
    }

    testWidgets('one song change: one fade of eight steps, and no more', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      var root = 0, themed = 0, plain = 0;
      await tester.pumpWidget(
        app(
          colors,
          onRoot: () => root++,
          onThemed: () => themed++,
          onPlain: () => plain++,
        ),
      );
      await tester.pumpAndSettle();
      final own = Theme.of(tester.element(find.byType(_AccentText)))
          .colorScheme
          .primary;
      root = themed = plain = 0;

      // A new song: nothing until the cover has stayed.
      source.value = _palette(_blue);
      await tester.pump(const Duration(milliseconds: 500));
      expect(root, 0);
      await tester.pump(const Duration(milliseconds: 250));
      expect(colors.changes, 1);

      // The fade, frame by frame at 120 Hz.
      var frames = 0;
      while (tester.binding.hasScheduledFrame && frames < 400) {
        await tester.pump(const Duration(milliseconds: 8));
        frames++;
      }
      expect(frames, greaterThan(40), reason: 'the fade ran on many frames');
      // The app was built once per step, not once per frame; what does
      // not use the theme was not built at all.
      expect(root, artworkThemeSteps);
      expect(themed, artworkThemeSteps);
      expect(plain, 0);

      final accent = Theme.of(tester.element(find.byType(_AccentText)))
          .colorScheme
          .primary;
      expect(accent, isNot(own));
      expect(
        accent,
        artworkAccent(
          _blue,
          dark: true,
          neutrals: OngakuPalette.base.neutrals(true),
        ).accent,
      );

      // Nothing more afterwards, however long the song plays.
      await tester.pump(const Duration(seconds: 30));
      expect(root, artworkThemeSteps);
      expect(colors.changes, 1);

      // The next song has the same cover: no build at all.
      source.value = _palette(const Color(0xFF2658C4));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(root, artworkThemeSteps);
      expect(colors.changes, 1);
    });

    testWidgets('the accent goes from one cover to the next, step by step', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      final seen = <Color>[];
      await tester.pumpWidget(
        app(colors, onRoot: () {}, onThemed: () {}, onPlain: () {}),
      );
      source.value = _palette(_blue);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final from = Theme.of(tester.element(find.byType(_AccentText)))
          .colorScheme
          .primary;

      source.value = _palette(_orange);
      await tester.pump(const Duration(milliseconds: 750));
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 8));
        final scheme = Theme.of(tester.element(find.byType(_AccentText)))
            .colorScheme;
        if (seen.isEmpty || seen.last != scheme.primary) {
          seen.add(scheme.primary);
        }
        // Readable at every step.
        expect(
          artworkContrast(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
        );
      }
      final to = artworkAccent(
        _orange,
        dark: true,
        neutrals: OngakuPalette.base.neutrals(true),
      ).accent;
      expect(seen.last, to);
      expect(seen.first, isNot(to));
      expect(seen.length, inInclusiveRange(artworkThemeSteps - 1, 9));
      expect(seen, isNot(contains(from)));
    });

    testWidgets('option off: the theme never changes with the songs', (
      tester,
    ) async {
      enabled.value = false;
      final colors = colorsFor();
      addTearDown(colors.dispose);
      var root = 0, themed = 0, plain = 0;
      await tester.pumpWidget(
        app(
          colors,
          onRoot: () => root++,
          onThemed: () => themed++,
          onPlain: () => plain++,
        ),
      );
      await tester.pumpAndSettle();
      final own = Theme.of(tester.element(find.byType(_AccentText)))
          .colorScheme
          .primary;
      root = themed = plain = 0;

      for (final seed in [_blue, _orange, _green]) {
        source.value = _palette(seed);
        await tester.pump(const Duration(seconds: 3));
      }
      await tester.pumpAndSettle();
      expect(root, 0);
      expect(themed, 0);
      expect(plain, 0);
      expect(colors.changes, 0);
      expect(
        Theme.of(tester.element(find.byType(_AccentText))).colorScheme.primary,
        own,
      );
    });

    testWidgets('light, dark and pure black stay the chosen ones', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      source.value = _palette(_orange);
      await tester.pump(const Duration(seconds: 1));
      expect(colors.seed, _orange);

      for (final dark in [true, false]) {
        themes.brightness = dark ? Brightness.dark : Brightness.light;
        final neutrals = OngakuPalette.base.neutrals(dark);
        final scheme = getOngakuColorScheme(null, null, artwork: colors);
        expect(scheme.brightness, themes.brightness);
        expect(scheme.surface, neutrals.background);
        expect(scheme.surfaceContainerLow, neutrals.grouped);
        expect(scheme.onSurface, neutrals.label);
        expect(
          scheme.primary,
          artworkAccent(_orange, dark: dark, neutrals: neutrals).accent,
        );
        expect(
          artworkContrast(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          artworkContrast(scheme.primary, scheme.surface),
          greaterThanOrEqualTo(4.5),
        );
      }
      themes.brightness = Brightness.dark;
    });

    testWidgets('the glass takes the cover\'s tint, and gives it back', (
      tester,
    ) async {
      final colors = colorsFor();
      addTearDown(colors.dispose);
      late Color tint;
      Widget probe() => OndeaArtworkTheme(
        colors: colors,
        builder: (context, style) => MaterialApp(
          themeAnimationStyle: style,
          theme: getOngakuTheme(
            getOngakuColorScheme(null, null, artwork: colors),
          ),
          home: Builder(
            builder: (context) {
              tint = GlassSurface.tintOf(context, artwork: colors);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpWidget(probe());
      final plain = tint;
      source.value = _palette(_green);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tint, isNot(plain));
      expect(tint.a, plain.a, reason: 'as see-through as before');
      source.value = _palette(null);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tint, plain);
    });
  });
}

class _AccentText extends StatelessWidget {
  const _AccentText();

  @override
  Widget build(BuildContext context) =>
      Text('a', style: TextStyle(color: Theme.of(context).colorScheme.primary));
}
