import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/bibliotheque/playlist_export.dart';
import 'package:musify/ongaku/bibliotheque/playlist_export_sheet.dart';

const _yt = {
  'ytid': 'dQw4w9WgXcQ',
  'title': 'Never Gonna Give You Up',
  'artist': 'Rick Astley',
  'album': 'Whenever You Need Somebody',
  'duration': 213,
};

const _tricky = {
  'ytid': 'abcdefghijk',
  'title': 'Hello, "World"\nPart 2',
  'artist': 'Zaz, Élodie & Cœur',
  'album': 'Été',
  'duration': '187',
};

const _local = {
  'ytid': 'local_42',
  'title': 'Démo',
  'artist': 'Moi',
  'audioPath': '/storage/emulated/0/Music/Démo.mp3',
  'duration': 61.6,
};

const _server = {
  'ytid': 'src:jellyfin:7f3a9c',
  'source': 'jellyfin',
  'title': 'Server Song',
  'artist': 'Band',
  'album': 'LP',
  'duration': 200,
  'streamUrl': 'http://192.168.1.20:8096/Audio/7f3a9c?api_key=SECRET',
  'audioPath': 'http://192.168.1.20:8096/x?token=SECRET',
};

void main() {
  group('M3U', () {
    test('header, EXTINF and the YouTube Music link', () {
      final text = ondeaPlaylistM3u('Ma playlist', [_yt]);
      expect(
        text,
        '#EXTM3U\n'
        '#PLAYLIST:Ma playlist\n'
        '#EXTINF:213,Rick Astley - Never Gonna Give You Up\n'
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ\n',
      );
    });

    test('line breaks never split an entry; accents stay', () {
      final lines = ondeaPlaylistM3u('A\nB', [_tricky]).split('\n');
      expect(lines[1], '#PLAYLIST:A B');
      expect(
        lines[2],
        '#EXTINF:187,Zaz, Élodie & Cœur - Hello, "World" Part 2',
      );
      expect(lines[3], 'https://music.youtube.com/watch?v=abcdefghijk');
    });

    test('a phone file gives its path', () {
      final text = ondeaPlaylistM3u('', [_local]);
      expect(text, contains('#EXTINF:62,Moi - Démo\n'));
      expect(text, contains('/storage/emulated/0/Music/Démo.mp3\n'));
    });

    test('a server song gives only its EXTINF line', () {
      final text = ondeaPlaylistM3u('x', [_server, _yt]);
      expect(text, isNot(contains('192.168')));
      expect(text, isNot(contains('SECRET')));
      expect(text, isNot(contains('src:')));
      expect(text, isNot(contains('jellyfin')));
      final lines = text.trim().split('\n');
      expect(lines[2], '#EXTINF:200,Band - Server Song');
      expect(lines[3], startsWith('#EXTINF:213'));
    });

    test('empty playlist, unknown length and bad ids', () {
      expect(ondeaPlaylistM3u('Vide', const []), '#EXTM3U\n#PLAYLIST:Vide\n');
      final text = ondeaPlaylistM3u('', [
        {'ytid': 'not an id', 'title': 'T'},
      ]);
      expect(text, '#EXTM3U\n#EXTINF:-1,T\n');
    });
  });

  group('CSV', () {
    test('BOM, header, CRLF, and quoting', () {
      final text = ondeaPlaylistCsv([_yt, _tricky]);
      expect(text.startsWith('﻿'), isTrue);
      final body = text.substring(1);
      expect(
        body,
        'Title,Artist,Album,Duration (s),URL\r\n'
        'Never Gonna Give You Up,Rick Astley,Whenever You Need Somebody,213,'
        'https://music.youtube.com/watch?v=dQw4w9WgXcQ\r\n'
        '"Hello, ""World""\nPart 2","Zaz, Élodie & Cœur",Été,187,'
        'https://music.youtube.com/watch?v=abcdefghijk\r\n',
      );
    });

    test('UTF-8 bytes keep the accents and start with the BOM', () {
      final bytes = ondeaPlaylistBytes(OndeaExportFormat.csv, 'x', [_tricky]);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes), contains('Élodie'));
    });

    test('a server song leaks nothing', () {
      final text = ondeaPlaylistCsv([_server]);
      expect(text, isNot(contains('192.168')));
      expect(text, isNot(contains('SECRET')));
      expect(text, isNot(contains('src:')));
      expect(text, endsWith('Server Song,Band,LP,200,\r\n'));
    });

    test('a phone file gives its path; empty playlist is just the header', () {
      expect(
        ondeaPlaylistCsv([_local]),
        contains('Démo,Moi,,62,/storage/emulated/0/Music/Démo.mp3\r\n'),
      );
      expect(
        ondeaPlaylistCsv(const []),
        '﻿Title,Artist,Album,Duration (s),URL\r\n',
      );
    });

    test('formulas are not run by spreadsheets; -M- stays as it is', () {
      expect(ondeaCsvField('=HYPERLINK("x")'), '"\'=HYPERLINK(""x"")"');
      expect(ondeaCsvField('+33'), "'+33");
      expect(ondeaCsvField('@cmd'), "'@cmd");
      expect(ondeaCsvField('-1+2'), "'-1+2");
      expect(ondeaCsvField('-M-'), '-M-');
      expect(ondeaCsvField(' padded '), '" padded "');
      expect(ondeaCsvField(''), '');
    });
  });

  test('file names keep no path signs', () {
    expect(
      ondeaExportFileName('Rock/Pop: "best"?', OndeaExportFormat.m3u),
      'Rock Pop best.m3u',
    );
    expect(ondeaExportFileName('../..', OndeaExportFormat.csv), 'Playlist.csv');
    expect(ondeaExportFileName('Été', OndeaExportFormat.csv), 'Été.csv');
  });

  testWidgets('the sheet exports the chosen format to the chosen place', (
    tester,
  ) async {
    String? name;
    Uint8List? bytes;
    String? mime;
    final messages = <String>[];
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    Future<bool> sink(String n, Uint8List b, String m) async {
      name = n;
      bytes = b;
      mime = m;
      return true;
    }

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showOndeaExportSheet(
                context,
                title: 'Soirée',
                songs: [_yt, _server],
                share: sink,
                save: sink,
                notify: (_, m) => messages.add(m),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Exporter'), findsOneWidget);
    expect(find.text('Playlist M3U'), findsOneWidget);
    await tester.tap(find.text('Tableau CSV'));
    await tester.pump();
    await tester.tap(find.text('Enregistrer dans un dossier'));
    await tester.pumpAndSettle();
    expect(name, 'Soirée.csv');
    expect(mime, 'text/csv');
    final text = utf8.decode(bytes!);
    expect(text, contains('Never Gonna Give You Up'));
    expect(text, isNot(contains('192.168')));
    expect(find.text('Playlist M3U'), findsNothing);
    expect(messages, ['Playlist exportée']);
  });
}
