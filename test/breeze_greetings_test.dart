// Breeze 2.3: Home's greetings — pools, choice (seeded, stable, no repeat),
// flags from plain facts, and each greeting on one line at the cover-screen
// width.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/home/greeting_service.dart';
import 'package:musify/ongaku/home/greetings.dart';

Future<void> _loadInter() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  for (final font in manifest as List) {
    if (font['family'] != 'Inter') continue;
    final loader = FontLoader('Inter');
    for (final asset in font['fonts'] as List) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
}

const _titleStyle = TextStyle(
  fontFamily: 'Inter',
  fontSize: 34,
  fontWeight: FontWeight.w800,
  letterSpacing: -1.1,
  height: 1.1,
);

double _width(String text) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: _titleStyle),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return painter.width;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('pools', () {
    for (final language in ['fr', 'en']) {
      final pool = greetingPool(language)!;
      test('$language: at least 60, unique ids, short', () {
        expect(pool.length, greaterThanOrEqualTo(60));
        expect(pool.map((g) => g.id).toSet().length, pool.length);
        for (final g in pool) {
          expect(g.id.startsWith('$language.'), isTrue, reason: g.id);
          expect(g.text.length, lessThanOrEqualTo(28), reason: g.text);
          expect(g.text.trim(), g.text);
          // No emoji.
          expect(g.text.runes.every((r) => r < 0x2190), isTrue, reason: g.text);
          if (g.kind == GreetingKind.context) expect(g.flag, isNotNull);
        }
        final short = pool.where((g) => g.text.length <= 22).length;
        expect(short / pool.length, greaterThan(0.9));
      });
    }

    test('French: « vous », never tu/toi/ton, no gendered « prêt »', () {
      final informal = RegExp(
        r"(?<!\p{L})(tu|toi|ton|ta|tes|te|t'|t’|prête?|heureux|heureuse|contente?)(?!\p{L})",
        caseSensitive: false,
        unicode: true,
      );
      for (final g in frenchGreetings) {
        expect(informal.hasMatch(g.text), isFalse, reason: g.text);
      }
    });

    test('every part of every day has a classic greeting', () {
      for (final language in ['fr', 'en']) {
        for (var day = 0; day < 7; day++) {
          for (var hour = 0; hour < 24; hour++) {
            final time = DateTime(2026, 3, 2 + day, hour);
            final classics = greetingPool(language)!.where(
              (g) =>
                  g.kind == GreetingKind.classic &&
                  g.fits(time, const GreetingContext()),
            );
            expect(classics, isNotEmpty, reason: '$language $time');
          }
        }
      }
    });

    test('other languages have no pool', () {
      expect(greetingPool('de'), isNull);
      expect(
        pickGreeting(time: DateTime(2026, 1, 5, 9), language: 'ja'),
        isNull,
      );
    });
  });

  group('choice', () {
    test('periods by hour', () {
      expect(GreetingPeriod.of(DateTime(2026, 1, 1, 3)), GreetingPeriod.night);
      expect(
        GreetingPeriod.of(DateTime(2026, 1, 1, 6)),
        GreetingPeriod.earlyMorning,
      );
      expect(
        GreetingPeriod.of(DateTime(2026, 1, 1, 9)),
        GreetingPeriod.morning,
      );
      expect(GreetingPeriod.of(DateTime(2026, 1, 1, 13)), GreetingPeriod.lunch);
      expect(
        GreetingPeriod.of(DateTime(2026, 1, 1, 15)),
        GreetingPeriod.afternoon,
      );
      expect(
        GreetingPeriod.of(DateTime(2026, 1, 1, 19)),
        GreetingPeriod.evening,
      );
      expect(
        GreetingPeriod.of(DateTime(2026, 1, 1, 23)),
        GreetingPeriod.lateEvening,
      );
      expect(
        nextGreetingChange(DateTime(2026, 1, 1, 13, 20)),
        DateTime(2026, 1, 1, 14),
      );
      expect(
        nextGreetingChange(DateTime(2026, 1, 1, 23, 5)),
        DateTime(2026, 1, 2),
      );
    });

    test('same day and part of the day: same greeting', () {
      final a = pickGreeting(time: DateTime(2026, 5, 6, 9, 1), language: 'fr');
      final b = pickGreeting(
        time: DateTime(2026, 5, 6, 11, 59),
        language: 'fr',
      );
      expect(a!.id, b!.id);
    });

    test('the greeting fits its hour', () {
      for (var hour = 0; hour < 24; hour++) {
        for (var day = 1; day <= 28; day++) {
          final time = DateTime(2026, 5, day, hour);
          final g = pickGreeting(time: time, language: 'fr')!;
          expect(g.fits(time, const GreetingContext()), isTrue);
        }
      }
    });

    test('classic most of the time, specials sometimes', () {
      var classic = 0;
      var total = 0;
      for (var day = 0; day < 300; day++) {
        for (final hour in [9, 15, 20]) {
          final time = DateTime(2026, 1, 1 + day, hour);
          final g = pickGreeting(time: time, language: 'fr')!;
          total++;
          if (g.kind == GreetingKind.classic) classic++;
        }
      }
      expect(classic / total, inInclusiveRange(0.5, 0.75));
    });

    test('never the one shown last time', () {
      for (var seed = 0; seed < 200; seed++) {
        final time = DateTime(2026, 5, 6, 9);
        final first = pickGreeting(time: time, language: 'fr', seed: seed)!;
        final second = pickGreeting(
          time: time,
          language: 'fr',
          seed: seed,
          avoid: first.id,
        )!;
        expect(second.id, isNot(first.id));
      }
    });

    test('dates of the year win', () {
      expect(
        pickGreeting(time: DateTime(2026, 6, 21, 15), language: 'fr')!.text,
        'Fête de la musique',
      );
      expect(
        pickGreeting(time: DateTime(2026, 6, 21, 15), language: 'en')!.text,
        'World Music Day',
      );
      expect(
        pickGreeting(time: DateTime(2027, 1, 1, 10), language: 'fr')!.text,
        'Bonne année',
      );
      expect(
        pickGreeting(time: DateTime(2026, 12, 31, 21), language: 'fr')!.text,
        'Bon réveillon',
      );
    });

    test('a long absence wins', () {
      const context = GreetingContext({GreetingFlag.longAbsence});
      var hits = 0;
      for (var day = 1; day <= 28; day++) {
        final g = pickGreeting(
          time: DateTime(2026, 5, day, 10),
          language: 'fr',
          context: context,
        )!;
        if (g.flag == GreetingFlag.longAbsence) hits++;
      }
      expect(hits, greaterThanOrEqualTo(24));
    });

    test('weak flags show only sometimes', () {
      const context = GreetingContext({GreetingFlag.mixReady});
      var hits = 0;
      for (var day = 1; day <= 200; day++) {
        final g = pickGreeting(
          time: DateTime(2026, 1, day, 10),
          language: 'en',
          context: context,
        )!;
        if (g.flag == GreetingFlag.mixReady) hits++;
      }
      expect(hits, inInclusiveRange(40, 140));
    });

    test('days and seasons', () {
      final sunday = DateTime(2026, 5, 10, 10); // a Sunday
      expect(
        frenchGreetings
            .firstWhere((g) => g.id == 'fr.bon_dimanche')
            .fits(sunday, const GreetingContext()),
        isTrue,
      );
      expect(
        frenchGreetings
            .firstWhere((g) => g.id == 'fr.bon_dimanche')
            .fits(sunday.add(const Duration(days: 1)), const GreetingContext()),
        isFalse,
      );
      expect(
        frenchGreetings
            .firstWhere((g) => g.id == 'fr.bel_ete')
            .fits(DateTime(2026, 12, 1, 10), const GreetingContext()),
        isFalse,
      );
    });
  });

  group('flags', () {
    final now = DateTime(2026, 5, 6, 18);
    test('openings', () {
      expect(greetingFlags(now: now), {GreetingFlag.firstToday});
      expect(greetingFlags(now: now, lastOpen: DateTime(2026, 5, 5, 22)), {
        GreetingFlag.firstToday,
      });
      expect(greetingFlags(now: now, lastOpen: DateTime(2026, 5, 6, 9)), {
        GreetingFlag.comingBack,
      });
      expect(
        greetingFlags(now: now, lastOpen: DateTime(2026, 5, 6, 17)),
        isEmpty,
      );
      expect(greetingFlags(now: now, lastOpen: DateTime(2026, 4, 1)), {
        GreetingFlag.longAbsence,
      });
    });

    test('streak, busy week, mix, releases, offline', () {
      final flags = greetingFlags(
        now: now,
        lastOpen: DateTime(2026, 5, 6, 17),
        offline: true,
        daySeconds: [0, 5400, 5400, 5400, 5400, 5400, 5400, 5400],
        mixReady: true,
        newReleases: 2,
      );
      expect(flags, {
        GreetingFlag.offline,
        GreetingFlag.streak,
        GreetingFlag.busyWeek,
        GreetingFlag.mixReady,
        GreetingFlag.newReleases,
      });
      expect(
        greetingFlags(
          now: now,
          lastOpen: DateTime(2026, 5, 6, 17),
          daySeconds: [0, 900, 900, 0, 900, 900],
        ),
        isEmpty,
      );
    });
  });

  group('kept for the part of the day', () {
    setUpAll(() async {
      Hive.init((await Directory.systemTemp.createTemp('breeze_greet')).path);
      await Hive.openBox('settings');
    });
    tearDownAll(Hive.close);

    test('same slot after a restart, new one in the next part', () {
      BreezeGreetings.flags = (_, _) => const {};
      BreezeGreetings.resetForTests();
      final morning = DateTime(2026, 5, 6, 9);
      final first = BreezeGreetings.current('fr', now: morning)!;
      BreezeGreetings.resetForTests(); // a new start
      expect(
        BreezeGreetings.current(
          'fr',
          now: morning.add(const Duration(hours: 2)),
        )!.id,
        first.id,
      );
      BreezeGreetings.resetForTests();
      final lunch = BreezeGreetings.current(
        'fr',
        now: DateTime(2026, 5, 6, 12, 30),
      )!;
      expect(lunch.id, isNot(first.id));
      expect(BreezeGreetings.text('it', now: morning), isNull);
    });
  });

  group('one line at the cover-screen width', () {
    setUpAll(_loadInter);

    test('each greeting fits or shrinks a little', () {
      // Galaxy Z Fold cover screen: 344 dp; page margins 20, the two round
      // buttons (44) and their gaps (8).
      const available = 344.0 - 2 * 20 - 2 * (44 + 8);
      final scales = <String, double>{};
      for (final g in [...frenchGreetings, ...englishGreetings]) {
        final width = _width(g.text);
        scales[g.text] = width <= available ? 1 : available / width;
      }
      for (final entry in scales.entries) {
        expect(entry.value, greaterThanOrEqualTo(0.55), reason: entry.key);
      }
      // Most stay large.
      final large = scales.values.where((s) => s >= 0.7).length;
      expect(large / scales.length, greaterThan(0.6));
    });
  });
}
