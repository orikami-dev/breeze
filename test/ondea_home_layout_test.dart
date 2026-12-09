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
}
