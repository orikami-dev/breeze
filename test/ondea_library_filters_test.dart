import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/bibliotheque/library_filters.dart';

void main() {
  const offline = [
    {'ytid': 'a', 'title': 'A'},
    {'ytid': 'a', 'title': 'A again'},
    'not a song',
  ];
  const local = [
    {'title': 'Tape', 'artist': 'Me'},
    {'title': 'Tape', 'artist': 'Me'},
    {'title': 'Tape', 'artist': 'You'},
  ];
  const liked = [
    {'ytid': 'b'},
  ];
  const likedPlaylists = [
    {'ytid': 'p'},
  ];

  OndeaFilteredLibrary filter(OndeaLibraryFilter f) => ondeaFilterLibrary(
    f,
    offlineSongs: offline,
    offlinePlaylists: const [],
    localSongs: local,
    likedSongs: liked,
    likedCollections: likedPlaylists,
  );

  test('each chip keeps its own songs, once each', () {
    final downloaded = filter(OndeaLibraryFilter.downloaded);
    expect(downloaded.songs.map((s) => s['title']), ['A']);
    expect(downloaded.collections, isEmpty);

    final onDevice = filter(OndeaLibraryFilter.onDevice);
    expect(onDevice.songs, hasLength(2));
    expect(onDevice.collections, isEmpty);

    final likedOnly = filter(OndeaLibraryFilter.liked);
    expect(likedOnly.songs.single['ytid'], 'b');
    expect(likedOnly.collections.single['ytid'], 'p');
    expect(likedOnly.isEmpty, isFalse);
  });

  test('an empty filter says so', () {
    final empty = ondeaFilterLibrary(
      OndeaLibraryFilter.downloaded,
      offlineSongs: const [],
      offlinePlaylists: const [],
      localSongs: local,
      likedSongs: liked,
      likedCollections: likedPlaylists,
    );
    expect(empty.isEmpty, isTrue);
  });
}
