import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';
import 'package:rxdart/rxdart.dart';

/// A queue in memory, with the same rules as Musify's handler.
class _FakeQueue implements OndeaQueueSource {
  _FakeQueue(List<String> titles, this.currentIndex)
    : _songs = [
        for (final t in titles)
          {'ytid': t, 'title': t, 'artist': 'Artist', 'queueEntryId': 'e$t'},
      ] {
    _subject.add(List.unmodifiable(_songs));
  }

  final List<Map> _songs;
  final _subject = BehaviorSubject<List<Map>>();
  final _current = PublishSubject<void>();

  @override
  int currentIndex;

  final moves = <(String, int)>[];
  final removed = <int>[];
  final played = <int>[];
  var clears = 0;

  List<String> get titles => [for (final s in _songs) s['title'] as String];

  void _emit() => _subject.add(List.unmodifiable(_songs));

  @override
  Stream<List<Map>> get queue => _subject.stream;

  @override
  Stream<void> get currentChanges => _current.stream;

  @override
  Future<void> play(int index) async {
    played.add(index);
    currentIndex = index;
    _current.add(null);
  }

  @override
  Future<void> remove(int index) async {
    removed.add(index);
    _songs.removeAt(index);
    _emit();
  }

  @override
  Future<void> move(String entryId, int targetIndex) async {
    moves.add((entryId, targetIndex));
    final old = _songs.indexWhere((s) => s['queueEntryId'] == entryId);
    final song = _songs.removeAt(old);
    _songs.insert(targetIndex.clamp(0, _songs.length), song);
    _emit();
  }

  final restored = <(String, int)>[];

  @override
  Future<void> restore(Map song, int index) async {
    restored.add((song['title'] as String, index));
    _songs.insert(index.clamp(0, _songs.length), song);
    _emit();
  }

  @override
  Future<void> clearUpNext() async {
    clears++;
    _songs.removeRange(currentIndex + 1, _songs.length);
    _emit();
  }

  @override
  final ValueNotifier<bool> autoplay = ValueNotifier(true);

  @override
  void setAutoplay(bool on) => autoplay.value = on;

  @override
  final ValueNotifier<bool> offline = ValueNotifier(false);

  @override
  bool isLiked(Map song) => false;

  final likes = <String>[];

  @override
  Future<void> toggleLike(BuildContext context, Map song) async =>
      likes.add(song['title'] as String);
}

Future<void> _show(WidgetTester tester, _FakeQueue source) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.black,
        body: OndeaQueueView(
          source: source,
          artworkBuilder: (_) => const ColoredBox(color: Colors.grey),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Titles on screen, top to bottom.
List<String> _visibleOrder(WidgetTester tester, List<String> titles) {
  final shown =
      [
        for (final t in titles)
          if (find.text(t).evaluate().isNotEmpty) t,
      ]..sort(
        (a, b) => tester
            .getTopLeft(find.text(a))
            .dy
            .compareTo(tester.getTopLeft(find.text(b)).dy),
      );
  return shown;
}

void main() {
  testWidgets('dragging the handle moves a song down the queue', (
    tester,
  ) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D', 'E'], 0);
    await _show(tester, source);
    expect(_visibleOrder(tester, ['B', 'C', 'D', 'E']), ['B', 'C', 'D', 'E']);

    // B's handle, dragged a little more than two rows down: past the
    // middle of C and D, not of E.
    final handle = find.byIcon(Icons.drag_handle_rounded).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 14; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    // B goes after D: index 3 of the whole queue (A is playing).
    expect(source.moves, [('eB', 3)]);
    expect(source.titles, ['A', 'C', 'D', 'B', 'E']);
    expect(_visibleOrder(tester, ['B', 'C', 'D', 'E']), ['C', 'D', 'B', 'E']);
  });

  testWidgets('dragging up moves a song before the others', (tester) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D', 'E'], 0);
    await _show(tester, source);

    // E's handle, dragged to the top of the list.
    final handle = find.byIcon(Icons.drag_handle_rounded).last;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(source.moves, [('eE', 1)]);
    expect(source.titles, ['A', 'E', 'B', 'C', 'D']);
    expect(_visibleOrder(tester, ['B', 'C', 'D', 'E']), ['E', 'B', 'C', 'D']);
  });

  testWidgets('swiping left removes the song', (tester) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D'], 0);
    await _show(tester, source);

    await tester.drag(find.text('C'), const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(source.removed, [2]);
    expect(find.text('C'), findsNothing);
    expect(_visibleOrder(tester, ['B', 'D']), ['B', 'D']);

    // Breeze 2.3: « Annuler » puts the song back where it was.
    expect(find.text('Removed'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(source.restored, [('C', 2)]);
    expect(source.titles, ['A', 'B', 'C', 'D']);
    expect(_visibleOrder(tester, ['B', 'C', 'D']), ['B', 'C', 'D']);
    expect(find.text('Removed'), findsNothing);
  });

  testWidgets('a short swipe left springs back, nothing removed', (
    tester,
  ) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D'], 0);
    await _show(tester, source);

    await tester.drag(find.text('C'), const Offset(-60, 0));
    await tester.pumpAndSettle();

    expect(source.removed, isEmpty);
    expect(_visibleOrder(tester, ['B', 'C', 'D']), ['B', 'C', 'D']);
  });

  testWidgets('swiping right likes and keeps the song in the queue', (
    tester,
  ) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D'], 0);
    await _show(tester, source);

    await tester.drag(find.text('C'), const Offset(300, 0));
    await tester.pumpAndSettle();

    expect(source.likes, ['C']);
    expect(source.removed, isEmpty);
    expect(_visibleOrder(tester, ['B', 'C', 'D']), ['B', 'C', 'D']);
  });

  testWidgets('Clear empties Up Next and keeps the history', (tester) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D', 'E'], 2);
    await _show(tester, source);
    // The history is above, scrolled away but there.
    expect(find.text('History', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('Clear'));
    await tester.pump();

    expect(source.clears, 1);
    expect(source.titles, ['A', 'B', 'C']);
    expect(find.text('History', skipOffstage: false), findsOneWidget);
    expect(find.text('D'), findsNothing);
    expect(find.text('E'), findsNothing);
    expect(find.text('Nothing up next'), findsOneWidget);
    expect(find.text('Up Next cleared'), findsOneWidget);

    // The banner leaves by itself.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Up Next cleared'), findsNothing);
  });

  testWidgets('a song of the history plays again on tap', (tester) async {
    final source = _FakeQueue(['A', 'B', 'C', 'D'], 2);
    await _show(tester, source);

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();

    expect(source.played, [1]);
    // B plays: C and D follow, A is the history.
    expect(find.byIcon(Icons.drag_handle_rounded), findsNWidgets(2));
  });

  testWidgets('the autoplay switch is visible and follows offline mode', (
    tester,
  ) async {
    final source = _FakeQueue(['A', 'B'], 0);
    await _show(tester, source);

    expect(find.text('Autoplay'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(source.autoplay.value, isFalse);

    await tester.tap(find.text('Autoplay'));
    await tester.pumpAndSettle();
    expect(source.autoplay.value, isTrue);

    source.offline.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Unavailable offline.'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(source.autoplay.value, isTrue);
  });
}
