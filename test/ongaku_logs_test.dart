import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/services/ongaku_logs.dart';

void main() {
  test('the scrubber removes what is personal', () {
    final scrubber = OngakuScrubber(
      titles: ['Paper Moons', 'Paper Moons (Live)'],
      artists: ['Nova Lane'],
      albums: ['Night Drive'],
      deviceNames: ['Living room speaker'],
    );
    final out = scrubber.scrub(
      'mail jane.doe@example.com\n'
      'file /storage/emulated/0/Music/song.mp3 ok\n'
      'url https://example.com/watch?v=abc&token=1 end\n'
      'ip 192.168.1.20 mac 3C:22:FB:10:AA:01\n'
      'Paper Moons (Live) by nova lane on Night Drive\n'
      'output Living room speaker\n'
      'play dQw4w9WgXcQ then dQw4w9WgXcQ then PLabcdefghijklmn\n'
      'player: completed exception',
    );
    expect(out, contains('<email>'));
    expect(out, isNot(contains('jane')));
    expect(out, contains('file <fichier> ok'));
    expect(out, contains('https://example.com/watch?<masqué> end'));
    expect(out, contains('ip <ip> mac <mac>'));
    expect(out, contains('<titre> by <artiste> on <album>'));
    expect(out, contains('output <appareil>'));
    expect(out, matches(RegExp(r'play (<id-\d>) then \1 then <id-\d>')));
    expect(out, isNot(contains('dQw4w9WgXcQ')));
    // Ordinary 11-letter words stay.
    expect(out, contains('player: completed exception'));
  });

  test('synced devices and searches are removed too', () {
    final scrubber = OngakuScrubber(
      deviceNames: ['Breeze (JEAN-DESKTOP)'],
      searches: ['chansons pour Léa'],
    );
    final out = scrubber.scrub(
      'Local sync with Breeze (JEAN-DESKTOP) failed\n'
      'Error while searching YouTube Music artists for "chansons pour léa"',
    );
    expect(out, contains('Local sync with <appareil> failed'));
    expect(out, contains('artists for "<recherche>"'));
    expect(out, isNot(contains('JEAN')));
  });

  test('paths with spaces, desktop folders, IPv6 and encoded e-mails', () {
    final scrubber = OngakuScrubber(deviceNames: ['Pixel de Jean']);
    String scrub(String line) => scrubber.scrub(line);

    // Dart's own message: the whole quoted path, spaces included.
    expect(
      scrub(
        "FileSystemException: Cannot open file, path = '/storage/emulated/0/"
        "Music/Jean Dupont/Mon titre.mp3' (OS Error: No such file, errno = 2)",
      ),
      "FileSystemException: Cannot open file, path = '<fichier>' "
      '(OS Error: No such file, errno = 2)',
    );
    // Unquoted: up to the file name, the words after it stay.
    expect(
      scrub(
        'loading /storage/emulated/0/Download/Jean Dupont/Ma chanson.mp3 now',
      ),
      'loading <fichier> now',
    );
    expect(
      scrub('java.io.FileNotFoundException: /sdcard/A B/c d.flac: open failed'),
      'java.io.FileNotFoundException: <fichier>: open failed',
    );
    // A folder with spaces and no file name: all of it goes.
    expect(
      scrub('scanning /storage/emulated/0/Jean Dupont'),
      'scanning <fichier>',
    );
    expect(scrub('/home/jean/Music/song.mp3'), '<fichier>');
    expect(scrub(r'C:\Users\Jean\Music\song.mp3'), '<fichier>');
    expect(scrub('to=jean.dupont%40gmail.com'), 'to=<email>');
    expect(
      scrub('peer fe80::1c2d:3e4f:5a6b:7c8d%wlan0 and ::1 down'),
      'peer <ip> and <ip> down',
    );
    expect(
      scrub('Automatic local sync with Pixel de Jean failed'),
      'Automatic local sync with <appareil> failed',
    );
    // Times and stack frames are not addresses.
    const kept = '[2026-12-07 20:30:45.123] at x.dart:123:45 std::string';
    expect(scrub(kept), kept);
  });

  test('the journal keeps the last lines only', () {
    for (var i = 0; i < ongakuJournalLines + 20; i++) {
      OngakuJournal.add('line $i');
    }
    final lines = OngakuJournal.text.split('\n');
    expect(lines.length, ongakuJournalLines);
    expect(lines.last, 'line ${ongakuJournalLines + 19}');
  });

  // Breeze 3.0.3 (security).
  test('the scrubber removes the music servers and the account names', () {
    final scrubber = OngakuScrubber(
      servers: ['music.dupont.example', 'Chez Jean', ''],
      accounts: ['jean', 'Moi', 'jd'],
    );
    final out = scrubber.scrub(
      'ClientException with SocketException: Failed host lookup: '
      "'music.dupont.example' (OS Error: No address associated with "
      'hostname, errno = 7), uri=https://music.dupont.example/rest/ping.view'
      '?u=jean&t=abc\n'
      'Music server Chez Jean: user jean signed in, profile Moi\n'
      'memoire, moins, jeans, jd',
    );
    expect(out, isNot(contains('dupont')));
    expect(out, contains("Failed host lookup: '<serveur>'"));
    expect(out, contains('uri=https://<serveur>/rest/ping.view?<masqué>'));
    expect(
      out,
      contains(
        'Music server <serveur>: user <compte> signed in, '
        'profile <compte>',
      ),
    );
    // Only whole words, and nothing as short as two letters.
    expect(out, contains('memoire, moins, jeans, jd'));
  });
}
