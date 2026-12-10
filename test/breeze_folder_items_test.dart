// Breeze 2.3 « Dossiers »: smart and followed playlists placed in folders
// by reference (read, move, back to the root, deleted folders and
// playlists forgotten).

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/playlists/folder_items.dart';

void main() {
  test('reads the stored map, dropping anything malformed', () {
    expect(readFolderItems(null), isEmpty);
    expect(readFolderItems('x'), isEmpty);
    final items = readFolderItems({
      'f1': ['smart:a', 'PL1', 3, ''],
      'f2': 'nope',
      '': ['smart:b'],
      'f3': <String>[],
      'f4': ['smart:a', 'smart:c'],
    });
    // A playlist is in one folder only: the first place wins.
    expect(items, {
      'f1': ['smart:a', 'PL1'],
      'f4': ['smart:c'],
    });
  });

  test('moves into a folder, then another, then back to the root', () {
    var items = <String, List<String>>{};
    items = moveFolderItem(items, 'smart:a', 'f1');
    items = moveFolderItem(items, 'PL1', 'f1');
    expect(items, {
      'f1': ['smart:a', 'PL1'],
    });
    expect(folderOfItem(items, 'PL1'), 'f1');

    items = moveFolderItem(items, 'smart:a', 'f2');
    expect(items, {
      'f1': ['PL1'],
      'f2': ['smart:a'],
    });

    items = moveFolderItem(items, 'PL1', null);
    expect(items, {
      'f2': ['smart:a'],
    });
    expect(folderOfItem(items, 'PL1'), isNull);
  });

  test('moving into the same folder keeps one place, at the end', () {
    var items = {
      'f1': ['a', 'b'],
    };
    items = moveFolderItem(items, 'a', 'f1');
    expect(items, {
      'f1': ['b', 'a'],
    });
  });

  test('does not change the map it was given', () {
    final items = {
      'f1': ['a'],
    };
    moveFolderItem(items, 'a', 'f2');
    expect(items, {
      'f1': ['a'],
    });
  });

  test('a deleted folder sends its playlists back to the root', () {
    final items = {
      'f1': ['smart:a'],
      'gone': ['smart:b', 'PL1'],
    };
    expect(keysInFolders(items, {'f1'}), {'smart:a'});
    final pruned = pruneFolderItems(
      items,
      folderIds: {'f1'},
      exists: (_) => true,
    );
    expect(pruned, {
      'f1': ['smart:a'],
    });
  });

  test('deleted or unliked playlists are forgotten', () {
    final pruned = pruneFolderItems(
      {
        'f1': ['smart:a', 'smart:deleted'],
        'f2': ['PLunliked'],
      },
      folderIds: {'f1', 'f2'},
      exists: (key) => key == 'smart:a',
    );
    expect(pruned, {
      'f1': ['smart:a'],
    });
  });

  test('compares maps', () {
    expect(
      sameFolderItems(
        {
          'f': ['a', 'b'],
        },
        {
          'f': ['a', 'b'],
        },
      ),
      isTrue,
    );
    expect(
      sameFolderItems(
        {
          'f': ['a', 'b'],
        },
        {
          'f': ['b', 'a'],
        },
      ),
      isFalse,
    );
    expect(sameFolderItems({}, {'f': []}), isFalse);
  });
}
