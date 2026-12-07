import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/song_selection.dart';

/// Records what the action bar asks for, without a player.
class _FakeActions extends OndeaSongActions {
  final calls = <String>[];
  final toasts = <String>[];
  final downloaded = <String>{'b'};

  @override
  bool get offline => false;

  @override
  Future<void> playNext(List<Map> songs) async =>
      calls.add('next:${songs.map((s) => s['ytid']).join(',')}');

  @override
  Future<void> addToQueue(List<Map> songs) async =>
      calls.add('queue:${songs.map((s) => s['ytid']).join(',')}');

  @override
  void addToPlaylist(BuildContext context, List<Map> songs) =>
      calls.add('playlist:${songs.map((s) => s['ytid']).join(',')}');

  @override
  bool isDownloaded(Map song) => downloaded.contains(song['ytid']);

  @override
  Future<bool> download(Map song) async {
    calls.add('download:${song['ytid']}');
    downloaded.add(song['ytid'] as String);
    return true;
  }

  @override
  Future<bool> removeDownload(Map song) async {
    calls.add('undownload:${song['ytid']}');
    return downloaded.remove(song['ytid']);
  }

  @override
  void toast(BuildContext context, String text) => toasts.add(text);
}

void main() {
  final songs = <Map>[
    {'ytid': 'a', 'title': 'Alpha', 'artist': 'X'},
    {'ytid': 'b', 'title': 'Bravo', 'artist': 'Y'},
    {'ytid': 'local_c', 'title': 'Charlie', 'artist': 'Z'},
  ];

  late _FakeActions actions;
  late List<String> played;
  late List<List<Map>> removed;

  Future<void> pump(WidgetTester tester, {bool removable = true}) async {
    tester.view.physicalSize = const Size(400, 800) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OndeaSongSelectionScope(
            songs: () => songs,
            actions: actions,
            removal: removable
                ? OndeaSelectionRemoval(
                    kind: OndeaRemovalKind.playlist,
                    onRemove: removed.add,
                  )
                : null,
            child: ListView(
              children: [
                for (final song in songs)
                  OndeaSelectableSong(
                    song: song,
                    child: ListTile(
                      title: Text(song['title'] as String),
                      onTap: () => played.add(song['ytid'] as String),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  setUp(() {
    actions = _FakeActions();
    played = [];
    removed = [];
  });

  testWidgets('a tap plays, a long press starts the selection', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Alpha'));
    expect(played, ['a']);
    expect(find.text('Select All'), findsNothing);

    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('Select All'), findsOneWidget);

    // In selection, a tap selects instead of playing.
    await tester.tap(find.text('Charlie'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(played, ['a']);

    // Deselecting everything leaves the selection.
    await tester.tap(find.text('Alpha'));
    await tester.tap(find.text('Charlie'));
    await tester.pumpAndSettle();
    expect(find.text('Select All'), findsNothing);
  });

  testWidgets('select all, then play next in the list order', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Charlie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select All'));
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);
    expect(find.text('Deselect All'), findsOneWidget);

    await tester.tap(find.text('Play Next'));
    await tester.pumpAndSettle();
    expect(actions.calls, ['next:a,b,local_c']);
    expect(actions.toasts, ['3 songs will play next']);
    expect(find.text('Play Next'), findsNothing);
  });

  testWidgets('add to queue and to a playlist', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Bravo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Queue'));
    await tester.pumpAndSettle();
    expect(actions.calls, ['queue:b']);

    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bravo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Playlist'));
    await tester.pumpAndSettle();
    expect(actions.calls.last, 'playlist:a,b');
  });

  testWidgets('download skips local and downloaded songs', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select All'));
    await tester.pumpAndSettle();
    // 'b' is downloaded: both actions are offered.
    expect(find.text('Remove Download'), findsOneWidget);
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(actions.calls, ['download:a']);
    expect(actions.toasts.last, '1 song downloaded');
  });

  testWidgets('remove download and remove from playlist ask first', (
    tester,
  ) async {
    await pump(tester);
    await tester.longPress(find.text('Bravo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove Download'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete the download'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(actions.calls, ['undownload:b']);

    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Charlie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from Playlist'));
    await tester.pumpAndSettle();
    expect(find.text('Remove 2 songs from the playlist?'), findsOneWidget);
    // Cancel keeps everything.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Remove from Playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(removed.single.map((s) => s['ytid']), ['a', 'local_c']);
    expect(actions.toasts.last, '2 songs removed');
  });

  testWidgets('no remove action where songs cannot be removed', (
    tester,
  ) async {
    await pump(tester, removable: false);
    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('Remove from Playlist'), findsNothing);
    expect(find.text('Play Next'), findsOneWidget);
  });

  testWidgets('back leaves the selection, not the page', (tester) async {
    await pump(tester);
    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(find.text('1 selected'), findsNothing);
    expect(find.text('Alpha'), findsOneWidget);

    // The cross leaves it too.
    await tester.longPress(find.text('Bravo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancel selection'));
    await tester.pumpAndSettle();
    expect(find.text('Select All'), findsNothing);
  });

  test('the selection keeps the list order and ignores missing songs', () {
    final selection = OndeaSongSelection()
      ..start(songs[2])
      ..toggle(songs[0])
      ..toggle({'ytid': 'gone'});
    expect(selection.count, 3);
    expect(selection.pick(songs).map((s) => s['ytid']), ['a', 'local_c']);
    selection.clear();
    expect(selection.active, isFalse);
    expect(selection.count, 0);
  });
}
