import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart' show Color, ThemeMode;
import 'package:musify/ongaku/theme/ongaku_palettes.dart';

/// Ondéa Glass is the default theme (saved as `ongaku`) and the others are
/// its variants; every theme has its launcher alias and icons.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Breeze comes first, then its variants', () {
    expect(OngakuPalette.values.first, OngakuPalette.base);
    expect(OngakuPalette.base.name, 'ongaku');
    expect(OngakuPalette.base.label, 'Breeze');
    expect(OngakuPalette.base.isVariant, isFalse);
    expect(OngakuPalette.variants, OngakuPalette.values.skip(1).toList());
    expect(OngakuPalette.variants.every((p) => p.isVariant), isTrue);
    // Ondéa Glass takes the accent picked in Couleur; each variant its own.
    expect(OngakuPalette.base.accent(true), isNull);
    for (final variant in OngakuPalette.variants) {
      expect(variant.accent(true), isNotNull, reason: variant.name);
      expect(variant.accent(false), isNotNull, reason: variant.name);
    }
    expect(OngakuPalette.values.map((p) => p.name), isNot(contains('glass')));
  });

  test('Système gives the icon that follows the phone', () {
    expect(
      ondeaLauncherAlias(OngakuPalette.matcha, ThemeMode.system),
      'matcha_auto',
    );
    expect(ondeaLauncherAlias(OngakuPalette.base, ThemeMode.dark), 'ongaku');
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    for (final palette in OngakuPalette.values) {
      expect(manifest, contains('palette.${palette.iconName}_auto"'));
    }
  });

  test('the OLED switch turns any night black, texts kept', () {
    for (final palette in OngakuPalette.values) {
      final oled = palette.neutrals(true, oled: true);
      expect(oled.background, const Color(0xFF000000), reason: palette.name);
      expect(oled.label, palette.night.label);
      expect(
        palette.neutrals(false, oled: true).background,
        palette.day.background,
      );
    }
    // Sumi's night is grey like the others now.
    expect(OngakuPalette.sumi.night.background, isNot(const Color(0xFF000000)));
  });

  test('stored names: glass and unknown values give Breeze Glass', () {
    expect(OngakuPalette.fromName('ongaku'), OngakuPalette.base);
    expect(OngakuPalette.fromName('glass'), OngakuPalette.base);
    expect(OngakuPalette.fromName('from a newer version'), OngakuPalette.base);
    expect(OngakuPalette.fromName(null), OngakuPalette.base);
    expect(OngakuPalette.fromName(42), OngakuPalette.base);
    for (final palette in OngakuPalette.values) {
      expect(OngakuPalette.fromName(palette.name), palette);
    }
  });

  group('saved theme', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('ondea_palette_test');
      Hive.init(root.path);
      await Hive.openBox('settings');
    });

    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    test('glass (first 2.0 builds) is read and saved again as ongaku', () {
      final settings = Hive.box('settings')..put('ongakuPalette', 'glass');
      ongakuReloadPalette();
      expect(ongakuPalette.value, OngakuPalette.base);
      expect(settings.get('ongakuPalette'), 'ongaku');
    });

    test('a variant stays as it is', () {
      final settings = Hive.box('settings')..put('ongakuPalette', 'sakura');
      ongakuReloadPalette();
      expect(ongakuPalette.value, OngakuPalette.sakura);
      expect(settings.get('ongakuPalette'), 'sakura');
    });

    test('nothing saved: Breeze Glass, and nothing written', () {
      final settings = Hive.box('settings');
      ongakuReloadPalette();
      expect(ongakuPalette.value, OngakuPalette.base);
      expect(settings.containsKey('ongakuPalette'), isFalse);
    });
  });

  test('every theme has its launcher alias and icons', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    const res = 'android/app/src/main/res';
    for (final palette in OngakuPalette.values) {
      expect(
        manifest,
        contains('"dev.orikami.breeze.palette.${palette.iconName}"'),
        reason: palette.name,
      );
      expect(File(palette.iconAsset).existsSync(), isTrue);
      final launcher = palette == OngakuPalette.base
          ? 'ic_launcher'
          : 'ic_launcher_${palette.name}';
      expect(
        File('$res/mipmap-anydpi-v26/$launcher.xml').existsSync(),
        isTrue,
        reason: launcher,
      );
      // Legacy tile (Android 7): WebP, lossy since 3.1 (the main one stays PNG, it is
      // also the Windows icon).
      expect(
        File('$res/mipmap-xxxhdpi/$launcher.png').existsSync() ||
            File('$res/mipmap-xxxhdpi/$launcher.webp').existsSync(),
        isTrue,
        reason: launcher,
      );
    }
    // Breeze 2.3 (léger): flat adaptive layers, a vector b on a tile colour.
    final adaptive = File('$res/mipmap-anydpi-v26/ic_launcher.xml')
        .readAsStringSync();
    expect(adaptive, contains('@color/ic_launcher_adaptive_back'));
    expect(adaptive, contains('@drawable/ic_launcher_adaptive_fore'));
    expect(adaptive, contains('@drawable/ic_launcher_monochrome'));
    expect(
      File('$res/drawable/ic_launcher_adaptive_fore.xml').existsSync(),
      isTrue,
    );
    expect(
      File('$res/values/ic_launcher_tiles.xml').readAsStringSync(),
      contains('name="ic_launcher_adaptive_back"'),
    );
  });
}
