// Breeze 2.5 « Égaliseur automatique »: AutoEq's list and result files
// (formats as documented in the project's results), the conversion to the
// app's bands, search and model matching. No network.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/casque/autoeq_curve.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:musify/ongaku/sound/sound_math.dart' show bandCentres;

const fixedBand = '''
Preamp: -7.4 dB
Filter 1: ON PK Fc 31 Hz Gain 7.0 dB Q 1.41
Filter 2: ON PK Fc 62 Hz Gain 2.6 dB Q 1.41
Filter 3: ON PK Fc 125 Hz Gain -1.2 dB Q 1.41
Filter 4: ON PK Fc 250 Hz Gain -2.2 dB Q 1.41
Filter 5: ON PK Fc 500 Hz Gain 0.5 dB Q 1.41
Filter 6: ON PK Fc 1000 Hz Gain -1.0 dB Q 1.41
Filter 7: ON PK Fc 2000 Hz Gain 0.7 dB Q 1.41
Filter 8: ON PK Fc 4000 Hz Gain -1.2 dB Q 1.41
Filter 9: ON PK Fc 8000 Hz Gain 5.1 dB Q 1.41
Filter 10: ON PK Fc 16000 Hz Gain -3.6 dB Q 1.41
''';

const parametric = '''
Preamp: -6.1 dB
Filter 1: ON LSC Fc 105 Hz Gain 6.4 dB Q 0.70
Filter 2: ON PK Fc 8800 Hz Gain 5.1 dB Q 1.42
Filter 3: ON PK Fc 118 Hz Gain -3.1 dB Q 0.50
Filter 4: ON HSC Fc 10000 Hz Gain -2.1 dB Q 0.70
Filter 5: OFF PK Fc 1227 Hz Gain -12 dB Q 2.53
''';

const graphic =
    'GraphicEQ: 20 -0.2; 32 -0.2; 63 -2.8; 125 -7.0; 250 -8.1; 500 -6.5; '
    '1000 -6.8; 2000 -5.3; 4000 -5.3; 8000 -1.9; 16000 -9.1; 19871 -16.0';

const markdown = '''
# Recommended Results
This list has 6033 headphone models covered.

- [1MORE Aero (ANC Off)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off))
- [Sennheiser HD 650](./oratory1990/over-ear/Sennheiser%20HD%20650)
- [Sony WH-1000XM4](./oratory1990/over-ear/Sony%20WH-1000XM4)
- [Sony WH-1000XM4](./Rtings/HMS%20II.3%20over-ear/Sony%20WH-1000XM4) by Rtings on HMS II.3
- [Apple AirPods](./crinacle/711%20in-ear/Apple%20AirPods) by crinacle on 711
- [Evil](./a/b/../../../etc)
- [Evil 2](./a/b/c/d)
- [Mismatch](./a/b/Other)
- [Bose QuietComfort 35 II](./Rtings/Bruel%20&%20Kjaer%205128%20over-ear/Bose%20QuietComfort%2035%20II)
not a line
''';

List<AutoEqEntry> models(List<String> names) => [
  for (final name in names) AutoEqEntry(name: name, folder: 'src/over-ear'),
];

void main() {
  group('result files', () {
    test('a fixed band file gives its preamp and ten peaking filters', () {
      final curve = parseAutoEqFilters(fixedBand)!;
      expect(curve.preamp, -7.4);
      expect(curve.filters, hasLength(10));
      expect(curve.filters.first.type, AutoEqFilterType.peaking);
      expect(curve.filters.first.frequency, 31);
      expect(curve.filters.first.gain, 7.0);
      expect(curve.filters.first.q, 1.41);
      expect(curve.filters.last.frequency, 16000);
      expect(curve.filters.last.gain, -3.6);
    });

    test('a parametric file gives shelves and leaves out what is off', () {
      final curve = parseAutoEqFilters(parametric)!;
      expect(curve.preamp, -6.1);
      expect(curve.filters.map((f) => f.type), [
        AutoEqFilterType.lowShelf,
        AutoEqFilterType.peaking,
        AutoEqFilterType.peaking,
        AutoEqFilterType.highShelf,
      ]);
    });

    test('a graphic file gives rising points', () {
      final curve = parseAutoEqGraphic(graphic)!;
      expect(curve.points, hasLength(12));
      expect(curve.points.first, (20.0, -0.2));
      expect(curve.points.last, (19871.0, -16.0));
      expect(parseAutoEq(graphic)!.points, hasLength(12));
    });

    test('bad data is left out, never thrown', () {
      expect(parseAutoEqFilters(''), isNull);
      expect(parseAutoEqFilters('<html>404</html>'), isNull);
      expect(parseAutoEqGraphic('GraphicEQ: 20'), isNull);
      expect(parseAutoEqGraphic('GraphicEQ: a b; c d'), isNull);
      final curve = parseAutoEqFilters('''
Preamp: -900 dB
Filter 1: ON PK Fc 0 Hz Gain 3 dB Q 1
Filter 2: ON PK Fc 1000 Hz Gain 99 dB Q 1
Filter 3: ON PK Fc 1000 Hz Gain 3 dB Q 0
Filter 4: ON XX Fc 1000 Hz Gain 3 dB Q 1
Filter 5: ON PK Fc 1000 Hz Gain 3 dB Q 1
Filter 6: ON PK Fc NaN Hz Gain 3 dB Q 1
''')!;
      expect(curve.preamp, isNull);
      expect(curve.filters, hasLength(1));
      // Points going back down in frequency are dropped.
      expect(
        parseAutoEqGraphic('GraphicEQ: 100 1; 50 2; 200 3')!.points,
        hasLength(2),
      );
      final many = [
        for (var i = 0; i < 100; i++)
          'Filter $i: ON PK Fc 1000 Hz Gain 1 dB Q 1',
      ].join('\n');
      expect(parseAutoEqFilters(many)!.filters, hasLength(autoEqMaxFilters));
    });
  });

  group('response', () {
    test('a peaking filter gives its gain at its centre, nothing far', () {
      const curve = AutoEqCurve(
        filters: [
          AutoEqFilter(
            type: AutoEqFilterType.peaking,
            frequency: 1000,
            gain: 6,
            q: 1.41,
          ),
        ],
      );
      expect(autoEqResponse(curve, 1000), closeTo(6, 0.05));
      expect(autoEqResponse(curve, 50), closeTo(0, 0.2));
      expect(autoEqResponse(curve, 15000), closeTo(0, 0.3));
    });

    test('shelves raise their side only', () {
      const low = AutoEqCurve(
        filters: [
          AutoEqFilter(
            type: AutoEqFilterType.lowShelf,
            frequency: 105,
            gain: 6,
            q: 0.7,
          ),
        ],
      );
      expect(autoEqResponse(low, 25), closeTo(6, 0.3));
      expect(autoEqResponse(low, 5000), closeTo(0, 0.1));
      const high = AutoEqCurve(
        filters: [
          AutoEqFilter(
            type: AutoEqFilterType.highShelf,
            frequency: 8000,
            gain: -4,
            q: 0.7,
          ),
        ],
      );
      expect(autoEqResponse(high, 100), closeTo(0, 0.1));
      expect(autoEqResponse(high, 19000), closeTo(-4, 0.5));
    });

    test('graphic points are joined on a logarithmic scale', () {
      const curve = AutoEqCurve(points: [(100, 0), (10000, 10)]);
      expect(autoEqResponse(curve, 50), 0);
      expect(autoEqResponse(curve, 1000), closeTo(5, 0.001));
      expect(autoEqResponse(curve, 20000), 10);
    });
  });

  group('conversion to the bands', () {
    test('fixed bands on the same centres keep their shape', () {
      final bands = autoEqToBands(parseAutoEqFilters(fixedBand)!, bandCentres);
      expect(bands.gains, hasLength(10));
      // The preamp takes the largest boost off: nothing is boosted.
      expect(bands.preamp, lessThan(-5));
      expect(bands.gains.reduce((a, b) => a > b ? a : b), closeTo(0, 0.05));
      const file = [7.0, 2.6, -1.2, -2.2, 0.5, -1.0, 0.7, -1.2, 5.1, -3.6];
      for (var i = 0; i < 10; i++) {
        expect(
          bands.gains[i] - bands.preamp,
          closeTo(file[i], 1.6),
          reason: 'band $i',
        );
      }
      // The shape: bass and 8 kHz above the rest.
      expect(bands.gains[0], greaterThan(bands.gains[3] + 6));
      expect(bands.gains[8], greaterThan(bands.gains[7] + 4));
    });

    test('other bands are read from the curve between its points', () {
      final curve = parseAutoEqGraphic(graphic)!;
      final five = autoEqToBands(curve, const [60, 230, 910, 3600, 14000]);
      expect(five.gains, hasLength(5));
      // Only cuts: no preamp needed, values as they are.
      expect(five.preamp, 0);
      expect(five.gains[0], closeTo(-2.8, 1.5));
      expect(five.gains[2], closeTo(-6.7, 0.8));
      expect(five.gains.every((g) => g <= 0), isTrue);
    });

    test('gains stay inside the range of the engine', () {
      const curve = AutoEqCurve(points: [(20, 28), (200, -28), (20000, -28)]);
      final bands = autoEqToBands(curve, bandCentres);
      expect(bands.gains.every((g) => g >= -12 && g <= 12), isTrue);
      expect(bands.gains.first, closeTo(0, 3));
      expect(bands.gains.last, -12);
      final narrow = autoEqToBands(curve, bandCentres, min: -6, max: 6);
      expect(narrow.gains.every((g) => g >= -6 && g <= 6), isTrue);
    });

    test('a flat or empty curve changes nothing', () {
      final bands = autoEqToBands(const AutoEqCurve(), bandCentres);
      expect(bands.preamp, 0);
      expect(bands.gains, List.filled(10, 0.0));
    });
  });

  group('list of models', () {
    test('reads AutoEq\'s markdown and refuses odd lines', () {
      final entries = parseAutoEqMarkdown(markdown);
      expect(entries.map((e) => e.name), [
        '1MORE Aero (ANC Off)',
        'Sennheiser HD 650',
        'Sony WH-1000XM4',
        'Apple AirPods',
        'Bose QuietComfort 35 II',
      ]);
      expect(entries[0].folder, 'HypetheSonics/GRAS RA0045 in-ear');
      expect(entries[0].form, AutoEqForm.inEar);
      expect(entries[1].form, AutoEqForm.overEar);
      expect(entries[1].source, 'oratory1990');
      // The first line of a model listed twice wins.
      expect(entries[2].folder, 'oratory1990/over-ear');
      expect(entries[4].folder, 'Rtings/Bruel & Kjaer 5128 over-ear');
    });

    test('the compact list reads back the same', () {
      final entries = parseAutoEqMarkdown(markdown);
      final text = encodeAutoEqIndex(entries);
      expect(decodeAutoEqIndex(text), entries);
      expect(decodeAutoEqIndex('nothing'), isEmpty);
      expect(decodeAutoEqIndex(''), isEmpty);
      // Lines that are not right are left out.
      final broken = '$text\nNo folder\t99\nSlash/name\t0\n\t0\nPlain';
      expect(decodeAutoEqIndex(broken), entries);
      expect(decodeAutoEqIndex('#breeze-autoeq 1\n@../x\nName\t0'), isEmpty);
    });

    test('the bundled list is AutoEq\'s, small and clean', () {
      final file = File('assets/casque/autoeq_index.txt.gz');
      final bytes = file.readAsBytesSync();
      expect(bytes.length, lessThan(100 * 1024));
      final entries = decodeAutoEqIndex(utf8.decode(gzip.decode(bytes)));
      expect(entries.length, greaterThan(5000));
      expect(entries.any((e) => e.name == 'Sennheiser HD 650'), isTrue);
      for (final entry in entries) {
        expect(autoEqSafeSegment(entry.name), isTrue, reason: entry.name);
        expect(entry.folder.split('/'), hasLength(2));
      }
    });
  });

  group('search', () {
    final entries = models([
      'Sony WH-1000XM3',
      'Sony WH-1000XM4',
      'Sony WF-1000XM4',
      'Sennheiser HD 650',
      'Beyerdynamic DT 770 Pro',
      'Audio-Technica ATH-M50x',
    ]);

    test('every word typed must be in the name', () {
      expect(searchAutoEq(entries, 'sony xm4').map((e) => e.name), [
        'Sony WF-1000XM4',
        'Sony WH-1000XM4',
      ]);
      expect(searchAutoEq(entries, 'wh1000').map((e) => e.name), [
        'Sony WH-1000XM3',
        'Sony WH-1000XM4',
      ]);
      expect(searchAutoEq(entries, 'HD650').single.name, 'Sennheiser HD 650');
      expect(searchAutoEq(entries, 'zzz'), isEmpty);
    });

    test('names starting with the search come first, and a limit', () {
      expect(searchAutoEq(entries, 'sen').first.name, 'Sennheiser HD 650');
      expect(searchAutoEq(entries, 'dt').first.name, 'Beyerdynamic DT 770 Pro');
      expect(searchAutoEq(entries, '', limit: 2), hasLength(2));
      expect(searchAutoEq(entries, 'béyer').single.name, contains('DT 770'));
    });
  });

  group('model of a Bluetooth name', () {
    final entries = models([
      'Sony WH-1000XM4',
      'Sony WH-1000XM4 (ANC Off)',
      'Samsung Galaxy Buds',
      'Samsung Galaxy Buds2',
      'Samsung Galaxy Buds2 Pro',
      'Apple AirPods Pro',
      'Apple AirPods',
      'JBL Tune 510BT',
      'Bose QuietComfort 35 II',
      'Sennheiser HD 650',
      'Sony MDR',
      'Jabra Elite 75t',
    ]);
    String? match(String name) => matchAutoEqModel(name, entries)?.name;

    test('a name that is the model, with or without its brand', () {
      expect(match('WH-1000XM4'), 'Sony WH-1000XM4');
      expect(match('LE_WH-1000XM4'), 'Sony WH-1000XM4');
      expect(match('Sony WH-1000XM4'), 'Sony WH-1000XM4');
      expect(match('JBL TUNE 510BT'), 'JBL Tune 510BT');
      expect(match('Jabra Elite 75t'), 'Jabra Elite 75t');
    });

    test('the longest model wins, a qualifier makes another model', () {
      expect(match('Galaxy Buds2 Pro'), 'Samsung Galaxy Buds2 Pro');
      expect(match('Galaxy Buds2 Pro (1A2B)'), 'Samsung Galaxy Buds2 Pro');
      expect(match('Galaxy Buds2'), 'Samsung Galaxy Buds2');
      // No "Buds3 Pro" in the list: nothing is better than a wrong model.
      expect(match('Galaxy Buds3 Pro'), isNull);
      expect(match('AirPods Pro'), 'Apple AirPods Pro');
      expect(match('AirPods Pro de Camille'), 'Apple AirPods Pro');
      expect(match('AirPods Max'), isNull);
    });

    test('names that say nothing give nothing', () {
      expect(match(''), isNull);
      expect(match('MDR'), isNull);
      expect(match('My Car'), isNull);
      expect(match('BT-SPEAKER'), isNull);
      expect(match('HD 650'), 'Sennheiser HD 650');
    });
  });
}
