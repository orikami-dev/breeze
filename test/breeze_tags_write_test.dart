// Breeze 2.5 « Modifier les infos »: tags written without touching the
// audio, read back, and the original kept when anything fails.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/tags/tag_access.dart';
import 'package:musify/ongaku/tags/tag_edit.dart';
import 'package:musify/ongaku/tags/tag_patch.dart';
import 'package:musify/ongaku/tags/tag_writer.dart';

import 'breeze_tags_fixtures.dart';

/// Replaces like the phone, but fails on the [failAt]-th replacement
/// after writing half the file (the worst case).
class _FailingAccess extends PlainTagFileAccess {
  _FailingAccess(this.failAt);

  final int failAt;
  int calls = 0;

  @override
  Future<void> replace(String target, String source) async {
    calls++;
    if (calls == failAt) {
      final bytes = File(source).readAsBytesSync();
      File(target).writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
      throw const FileSystemException('disk full');
    }
    await super.replace(target, source);
  }
}

class _DenyingAccess extends PlainTagFileAccess {
  _DenyingAccess();

  final asked = <List<String>>[];

  @override
  bool ownedByApp(String path) => false;

  @override
  Future<Map<String, bool>> requestWrite(List<String> paths) async {
    asked.add(paths);
    return {for (final p in paths) p: !p.contains('denied')};
  }
}

void main() {
  late Directory dir;
  late String work;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('breeze_tags');
    work = '${dir.path}/work';
  });

  tearDown(() => dir.deleteSync(recursive: true));

  String write(String name, Uint8List bytes) {
    final file = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    return file.path;
  }

  /// The audio part of a file: what follows its tag.
  Uint8List audioOf(String path) {
    final bytes = File(path).readAsBytesSync();
    final reader = File(path).openSync();
    try {
      final patch = buildTagPatch(reader, path, const TagEdit());
      return bytes.sublist(patch.keepFrom);
    } finally {
      reader.closeSync();
    }
  }

  Future<TagBatchResult> run(
    List<TagJob> jobs, {
    TagFileAccess access = const PlainTagFileAccess(),
    TagCancel? cancel,
  }) => runTagJobs(
    jobs,
    access: access,
    workDir: work,
    cancel: cancel,
    useIsolate: false,
  );

  const edit = TagEdit(
    title: 'Nouveau titre',
    artist: 'Zoé & les Ondes',
    album: 'Été',
    albumArtist: 'Divers',
    year: '2014',
    track: '3/12',
    genre: 'Jazz',
  );

  group('MP3 (ID3v2.3 and 2.4)', () {
    for (final major in [3, 4]) {
      test('v2.$major: edited frames replaced, the others and the audio '
          'kept', () async {
        final path = write('a$major.mp3', mp3Fixture(id3Major: major));
        final audio = audioOf(path);
        final result = await run([TagJob(path: path, edit: edit)]);
        expect(result.written, [path]);
        expect(result.skipped, isEmpty);

        final tags = readMetadata(File(path), getImage: true);
        final snapshot = readTagSnapshot(path);
        expect(tags.title, 'Nouveau titre');
        expect(snapshot.artist, 'Zoé & les Ondes');
        expect(tags.album, 'Été');
        expect(snapshot.albumArtist, 'Divers');
        expect(tags.year?.year, 2014);
        expect(tags.trackNumber, 3);
        expect(tags.genres.join(), contains('Jazz'));
        expect(tags.lyrics, 'Des paroles'); // USLT kept
        expect(tags.pictures, isEmpty);
        expect(audioOf(path), audio);
        final all = readAllMetadata(File(path)) as Mp3Metadata;
        expect(all.composer, 'Compositeur'); // TCOM kept
      });
    }

    test('a cover replaces the front cover only', () async {
      final path = write('c.mp3', mp3Fixture(id3Major: 3, withBackCover: true));
      final cover = tinyJpeg();
      await run([
        TagJob(
          path: path,
          edit: TagEdit(cover: cover),
        ),
      ]);
      final tags = readMetadata(File(path), getImage: true);
      expect(tags.pictures.first.bytes, cover);
      expect(tags.pictures.first.pictureType, PictureType.coverFront);
      expect(
        tags.pictures.where((p) => p.pictureType == PictureType.coverBack),
        hasLength(1),
      );
      expect(tags.title, 'Ancien titre'); // untouched
    });

    test('an MP3 without any tag gets one', () async {
      final path = write('n.mp3', mp3Fixture(id3Major: null));
      final audio = File(path).readAsBytesSync();
      await run([
        TagJob(
          path: path,
          edit: const TagEdit(title: 'Sans tag'),
        ),
      ]);
      expect(readMetadata(File(path)).title, 'Sans tag');
      expect(audioOf(path), audio);
    });

    test('an empty field is removed', () async {
      final path = write('e.mp3', mp3Fixture(id3Major: 4));
      await run([
        TagJob(
          path: path,
          edit: const TagEdit(album: ''),
        ),
      ]);
      final tags = readMetadata(File(path));
      expect(tags.album, isNull);
      expect(tags.title, 'Ancien titre');
    });

    test('ID3v2.2 and unsynchronised tags are left alone', () async {
      final v22 = write('v22.mp3', mp3Fixture(id3Major: 3, forceMajor: 2));
      final unsync = write('u.mp3', mp3Fixture(id3Major: 3, flags: 0x80));
      final before = {
        v22: File(v22).readAsBytesSync(),
        unsync: File(unsync).readAsBytesSync(),
      };
      final result = await run([
        TagJob(path: v22, edit: edit),
        TagJob(path: unsync, edit: edit),
      ]);
      expect(result.written, isEmpty);
      expect(result.skipped[v22], TagSkipReason.layout);
      expect(result.skipped[unsync], TagSkipReason.layout);
      for (final entry in before.entries) {
        expect(File(entry.key).readAsBytesSync(), entry.value);
      }
    });
  });

  group('FLAC', () {
    test('Vorbis comments replaced, the others, the vendor and the audio '
        'kept', () async {
      final path = write('a.flac', flacFixture());
      final audio = audioOf(path);
      final result = await run([TagJob(path: path, edit: edit)]);
      expect(result.written, [path]);
      final tags = readMetadata(File(path));
      expect(tags.title, 'Nouveau titre');
      expect(tags.artist, 'Zoé & les Ondes');
      expect(tags.albumArtist, 'Divers');
      expect(tags.year?.year, 2014);
      expect(tags.trackNumber, 3);
      expect(tags.duration, const Duration(seconds: 3));
      expect(audioOf(path), audio);
      final text = latin1.decode(File(path).readAsBytesSync());
      expect(text, contains('REPLAYGAIN_TRACK_GAIN=-6.5 dB'));
      expect(text, contains('LYRICS=Des paroles'));
      expect(text, contains('reference libFLAC'));
      expect(text, isNot(contains('TITLE=Ancien')));
    });

    test('a cover is added as a front cover picture', () async {
      final path = write('c.flac', flacFixture());
      final cover = tinyJpeg();
      await run([
        TagJob(
          path: path,
          edit: TagEdit(cover: cover),
        ),
      ]);
      final tags = readMetadata(File(path), getImage: true);
      expect(tags.pictures.single.bytes, cover);
      expect(tags.title, 'Ancien titre');
    });
  });

  test('formats without a safe writer are named and left alone', () async {
    final ogg = write(
      'a.ogg',
      Uint8List.fromList([...ascii.encode('OggS'), ...List.filled(60, 1)]),
    );
    final wav = write(
      'a.wav',
      Uint8List.fromList([...ascii.encode('RIFF'), ...List.filled(60, 1)]),
    );
    final m4a = write(
      'a.m4a',
      Uint8List.fromList([
        0,
        0,
        0,
        24,
        ...ascii.encode('ftypM4A '),
        ...List.filled(40, 0),
      ]),
    );
    final result = await run([
      for (final p in [ogg, wav, m4a]) TagJob(path: p, edit: edit),
    ]);
    expect(result.written, isEmpty);
    expect(result.skipped.values.toSet(), {TagSkipReason.format});
  });

  test(
    'a failure in the middle of a replacement puts the original back',
    () async {
      final first = write('1.mp3', mp3Fixture(id3Major: 3));
      final second = write('2.flac', flacFixture());
      final third = write('3.mp3', mp3Fixture(id3Major: 4));
      final originals = {
        for (final p in [first, second, third]) p: File(p).readAsBytesSync(),
      };
      final access = _FailingAccess(2);
      final result = await run([
        for (final p in [first, second, third]) TagJob(path: p, edit: edit),
      ], access: access);
      expect(result.written, [first, third]);
      expect(result.skipped.keys, [second]);
      expect(File(second).readAsBytesSync(), originals[second]);
      expect(readMetadata(File(first)).title, 'Nouveau titre');
      // Nothing left behind in the work folder.
      expect(
        Directory(work).listSync().whereType<File>().map((f) => f.path),
        isEmpty,
      );
    },
  );

  test('an interrupted batch is put back at the next run', () async {
    final path = write('k.mp3', mp3Fixture(id3Major: 3));
    final original = File(path).readAsBytesSync();
    Directory(work).createSync(recursive: true);
    final backup = '$work/x.orig';
    File(backup).writeAsBytesSync(original);
    File('$work/journal.json').writeAsStringSync(jsonEncode({path: backup}));
    // The app was killed while writing: the file is cut.
    File(path).writeAsBytesSync(original.sublist(0, 40));
    final restored = await recoverInterruptedTagWrites(
      access: const PlainTagFileAccess(),
      workDir: work,
    );
    expect(restored, 1);
    expect(File(path).readAsBytesSync(), original);
    expect(File('$work/journal.json').existsSync(), isFalse);
  });

  test('the journal never restores from outside its folder', () async {
    final path = write('j.mp3', mp3Fixture(id3Major: 3));
    final original = File(path).readAsBytesSync();
    final elsewhere = write('other.bin', Uint8List.fromList([1, 2, 3]));
    Directory(work).createSync(recursive: true);
    File('$work/journal.json').writeAsStringSync(jsonEncode({path: elsewhere}));
    await recoverInterruptedTagWrites(
      access: const PlainTagFileAccess(),
      workDir: work,
    );
    expect(File(path).readAsBytesSync(), original);
  });

  test('one consent for the batch; refused files are left alone', () async {
    final ok = write('ok.mp3', mp3Fixture(id3Major: 3));
    final denied = write('denied.mp3', mp3Fixture(id3Major: 3));
    final before = File(denied).readAsBytesSync();
    final access = _DenyingAccess();
    final result = await run([
      TagJob(path: ok, edit: edit),
      TagJob(path: denied, edit: edit),
    ], access: access);
    expect(access.asked, [
      [ok, denied],
    ]);
    expect(result.written, [ok]);
    expect(result.skipped[denied], TagSkipReason.access);
    expect(File(denied).readAsBytesSync(), before);
  });

  test('cancel stops between two files', () async {
    final a = write('a.mp3', mp3Fixture(id3Major: 3));
    final b = write('b.mp3', mp3Fixture(id3Major: 3));
    final cancel = TagCancel();
    final result = await runTagJobs(
      [TagJob(path: a, edit: edit), TagJob(path: b, edit: edit)],
      access: const PlainTagFileAccess(),
      workDir: work,
      cancel: cancel,
      useIsolate: false,
      onProgress: (done, total) {
        if (done == 1) cancel.cancel();
      },
    );
    expect(result.cancelled, isTrue);
    expect(result.written, [a]);
    expect(readMetadata(File(b)).title, 'Ancien titre');
  });

  group('normalising', () {
    test('years and track numbers', () {
      expect(TagEdit.normalizeYear('2014-05-01'), '2014');
      expect(TagEdit.normalizeYear(' '), '');
      expect(TagEdit.normalizeYear('14'), isNull);
      expect(TagEdit.normalizeYear('abcd'), isNull);
      expect(TagEdit.normalizeTrack('03'), '3');
      expect(TagEdit.normalizeTrack('3 / 12'), '3/12');
      expect(TagEdit.normalizeTrack('12/3'), '12');
      expect(TagEdit.normalizeTrack('0'), isNull);
      expect(TagEdit.normalizeTrack('A1'), isNull);
    });

    test('texts are trimmed, cleaned and capped; a cover must be a JPEG', () {
      final e = TagEdit(
        title: '  Un\u0000  titre\n ',
        artist: 'x' * 400,
        cover: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
      ).normalized();
      expect(e.title, 'Un titre');
      expect(e.artist!.length, TagEdit.maxLength);
      expect(e.cover, isNull);
    });
  });

  test('JPEG size is read from its frame header', () {
    expect(jpegSize(tinyJpeg()), (width: 2, height: 1));
  });
}
