// Ondéa: the dock's drop of glass, tapped or held and slid between tabs.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';

void main() {
  const tabs = [
    OndeaTab(
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: 'Accueil',
      branch: 0,
    ),
    OndeaTab(
      icon: Icons.explore_outlined,
      selectedIcon: Icons.explore_rounded,
      label: 'Explorer',
      branch: 1,
    ),
    OndeaTab(
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music_rounded,
      label: 'Bibliothèque',
      branch: 2,
    ),
    OndeaTab(
      icon: Icons.search_rounded,
      selectedIcon: Icons.search_rounded,
      label: 'Recherche',
      branch: 3,
    ),
  ];

  Future<List<int>> pump(WidgetTester tester) async {
    final chosen = <int>[];
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: StatefulBuilder(
                builder: (context, setState) => OndeaPillDock(
                  tabs: tabs,
                  selected: selected,
                  onSelected: (branch) {
                    chosen.add(branch);
                    setState(() => selected = branch);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return chosen;
  }

  testWidgets('a tap opens the tab', (tester) async {
    final chosen = await pump(tester);
    await tester.tap(find.text('Bibliothèque'));
    await tester.pumpAndSettle();
    expect(chosen, [2]);
  });

  testWidgets('held and slid, the tab under the finger opens on release', (
    tester,
  ) async {
    final chosen = await pump(tester);
    final from = tester.getCenter(find.text('Accueil'));
    final to = tester.getCenter(find.text('Recherche'));
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 1; i <= 10; i++) {
      await gesture.moveTo(Offset.lerp(from, to, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    // Nothing opens while the finger is still down.
    expect(chosen, isEmpty);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(chosen, [3]);
  });

  test('the drop stretches with speed, within limits', () {
    expect(ondeaLensStretch(0), 0);
    expect(ondeaLensStretch(4), closeTo(0.18, 1e-9));
    expect(ondeaLensStretch(100), 0.45);
  });
}
