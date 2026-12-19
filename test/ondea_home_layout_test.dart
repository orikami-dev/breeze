import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/home/home_layout.dart';

void main() {
  group('Accueil layout', () {
    test('nothing saved gives the standard Accueil, radios to add', () {
      final layout = HomeLayout.read(null, null);
      expect(layout.order, HomeSection.values);
      expect(layout.visible, isNot(contains(HomeSection.radios)));
      expect(layout.isStandard, isTrue);
    });

    test('saved order and hidden sections come back', () {
      // A save from before the radios existed, Replay moved to the top.
      final saved = [
        'replay',
        for (final s in HomeSection.values)
          if (s != HomeSection.replay && s != HomeSection.radios) s.name,
        'unknown',
        'resume',
      ];
      final layout = HomeLayout.read(saved, ['moods', 'nope']);
      expect(layout.order.first, HomeSection.replay);
      // The new section lands after the one it follows by default.
      expect(
        layout.order.indexOf(HomeSection.radios),
        layout.order.indexOf(HomeSection.values[HomeSection.radios.index - 1]) +
            1,
      );
      // Every section is there once, the unknown names are dropped.
      expect(layout.order.toSet(), HomeSection.values.toSet());
      expect(layout.order.length, HomeSection.values.length);
      expect(layout.hidden, contains(HomeSection.moods));
      // Sections missing from an older save keep their standard state.
      expect(layout.hidden, contains(HomeSection.radios));
      expect(layout.visible.first, HomeSection.replay);
    });

    test('toggle, move and reset', () {
      var layout = HomeLayout.standard.toggled(HomeSection.radios);
      expect(layout.visible, contains(HomeSection.radios));
      layout = layout.moved(layout.order.indexOf(HomeSection.radios), 0);
      expect(layout.order.first, HomeSection.radios);
      expect(layout.isStandard, isFalse);
      // Back to its place (Breeze 2.1: Podcasts now comes after it).
      layout = layout.moved(0, HomeSection.radios.index);
      expect(layout.order[HomeSection.radios.index], HomeSection.radios);
      layout = layout.toggled(HomeSection.radios);
      expect(layout.isStandard, isTrue);
    });
  });

  // Breeze 3.1: « Sorties de vos artistes » joined « Nouveautés de vos
  // artistes »; every way a 3.0 user could have left them.
  group('3.0 layouts with both artist sections', () {
    List<String> standard30() => [
      for (final s in HomeSection.values) ...[
        s.name,
        if (s == HomeSection.releases) 'sorties',
      ],
    ];

    void once(HomeLayout layout) {
      expect(layout.order.length, HomeSection.values.length);
      expect(layout.order.toSet(), HomeSection.values.toSet());
    }

    test('both shown: one, shown, in its place', () {
      final layout = HomeLayout.read(standard30(), ['radios']);
      once(layout);
      expect(layout.visible, contains(HomeSection.releases));
      expect(layout.isStandard, isTrue);
    });

    test('both hidden: hidden', () {
      final layout = HomeLayout.read(standard30(), [
        'radios',
        'releases',
        'sorties',
      ]);
      once(layout);
      expect(layout.hidden, contains(HomeSection.releases));
    });

    test('Sorties hidden, Nouveautés shown: shown where it was', () {
      final order = standard30()
        ..remove('releases')
        ..insert(0, 'releases');
      final layout = HomeLayout.read(order, ['sorties']);
      once(layout);
      expect(layout.order.first, HomeSection.releases);
      expect(layout.visible.first, HomeSection.releases);
    });

    test('Nouveautés hidden, Sorties shown and moved: shown at Sorties', () {
      final order = standard30()
        ..remove('sorties')
        ..add('sorties');
      final layout = HomeLayout.read(order, ['releases', 'moods']);
      once(layout);
      expect(layout.order.last, HomeSection.releases);
      expect(layout.visible.last, HomeSection.releases);
      // The rest keeps the user's order and choices.
      expect(layout.hidden, {HomeSection.moods});
      expect(layout.order.first, HomeSection.moods);
    });

    test('both moved, the first shown one gives the place', () {
      // replay, sorties, …, recent, releases: Sorties shown, first.
      final order = [
        'replay',
        'sorties',
        for (final s in HomeSection.values)
          if (s != HomeSection.replay && s != HomeSection.releases) s.name,
        'releases',
      ];
      final layout = HomeLayout.read(order, const []);
      once(layout);
      expect(layout.order.take(2), [HomeSection.replay, HomeSection.releases]);
      // Hidden first one: the shown second one gives the place.
      final other = HomeLayout.read(order, ['sorties']);
      once(other);
      expect(other.order.last, HomeSection.releases);
      expect(other.visible, contains(HomeSection.releases));
    });

    test('saved again, it stays the same and never says sorties', () {
      final layout = HomeLayout.read(standard30(), ['sorties', 'replay']);
      expect(layout.orderNames, isNot(contains('sorties')));
      expect(layout.hiddenNames, isNot(contains('sorties')));
      final again = HomeLayout.read(layout.orderNames, layout.hiddenNames);
      expect(again.order, layout.order);
      expect(again.hidden, layout.hidden);
    });

    test('a save from before Sorties (2.2) is unchanged', () {
      final order = [
        for (final s in HomeSection.values.reversed)
          if (s != HomeSection.podcasts) s.name,
      ];
      final layout = HomeLayout.read(order, ['releases']);
      once(layout);
      expect(layout.hidden, contains(HomeSection.releases));
      expect(layout.order.first, HomeSection.radios);
    });
  });
}
