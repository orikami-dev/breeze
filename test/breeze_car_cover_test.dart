import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/android/car_art.dart';
import 'package:musify/ongaku/brand.dart';

/// Breeze 3.0.2: the cover of the song playing in the car (« certaines
/// pochettes ne s'affichent pas, celle du titre précédent peut
/// apparaître »).
void main() {
  const https = 'https://lh3.googleusercontent.com/cover=w544-h544';
  const maxres = 'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg';

  MediaItem song(String id, String art, {Map<String, dynamic>? extras}) =>
      MediaItem(
        id: id,
        title: 'Titre $id',
        artUri: Uri.parse(art),
        extras: {
          'ytid': id,
          ...?extras,
          ...breezeCarArtExtra(Uri.parse(art), fdroid: false),
        },
      );

  String decoded(String carUri) {
    final segment = Uri.parse(carUri).pathSegments[1];
    return utf8.decode(base64Url.decode(base64Url.normalize(segment)));
  }

  group('the session only names a picture on the phone', () {
    late List<MediaItem> sent;
    late Map<String, String> disk;
    late Map<String, Completer<String?>> downloads;
    late List<String> asked;

    BreezeNowPlayingArt steps() => BreezeNowPlayingArt(
      cached: (uri) async => disk[uri.toString()],
      download: (uri, _) {
        asked.add(uri.toString());
        return downloads
            .putIfAbsent(uri.toString(), Completer<String?>.new)
            .future;
      },
      send: (item) async => sent.add(item),
      extras: (item, file) => breezeNowPlayingCarArt(item, file, fdroid: false),
      fallbacks: breezeArtFallbacks,
    );

    late Directory dir;
    setUp(() async {
      sent = [];
      disk = {};
      downloads = {};
      asked = [];
      dir = await Directory.systemTemp.createTemp('breeze_car_cover');
    });
    tearDown(() => dir.delete(recursive: true));

    Future<String> picture(String name, [int size = 10]) async {
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(List.filled(size, 7));
      return file.path;
    }

    test('a cover already downloaded: sent once, as its file', () async {
      disk[https] = await picture('a.img');
      await steps().run(song('a', https), () => true);
      expect(sent, hasLength(1));
      final car = sent.single.extras![breezeCarArtKey] as String;
      expect(car, startsWith('content://$androidApplicationId.ongaku.art/f/'));
      expect(decoded(car), disk[https]);
      expect(sent.single.extras!['artCacheFile'], disk[https]);
    });

    test('a new cover: the waiting picture, then the file', () async {
      final run = steps().run(song('b', https), () => true);
      await pumpEventQueue();
      expect(sent, hasLength(1));
      expect(
        sent.first.extras![breezeCarArtKey],
        'android.resource://$androidApplicationId/drawable/'
        '$breezeWaitingCoverDrawable',
      );
      expect(sent.first.extras!.containsKey('artCacheFile'), isFalse);
      downloads[https]!.complete(await picture('b.img'));
      await run;
      expect(sent, hasLength(2));
      expect(
        decoded(sent.last.extras![breezeCarArtKey] as String),
        endsWith('b.img'),
      );
    });

    test(
      'the previous song never comes back once the next one started',
      () async {
        var current = 'a';
        final slow = steps().run(song('a', https), () => current == 'a');
        await pumpEventQueue();
        current = 'b';
        disk['https://example.com/b.jpg'] = await picture('b.img');
        await steps().run(
          song('b', 'https://example.com/b.jpg'),
          () => current == 'b',
        );
        downloads[https]!.complete(await picture('a.img'));
        await slow;
        // a's waiting picture, then b with its cover; a's late cover is
        // dropped.
        expect(sent.map((i) => i.id), ['a', 'b']);
        expect(
          decoded(sent.last.extras![breezeCarArtKey] as String),
          endsWith('b.img'),
        );
      },
    );

    test('a missing 1280 px YouTube frame: the 640, then the 480', () async {
      final run = steps().run(song('c', maxres), () => true);
      await pumpEventQueue();
      downloads[maxres]!.complete(null);
      await pumpEventQueue();
      downloads['https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg']!.complete(
        null,
      );
      await pumpEventQueue();
      downloads['https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg']!.complete(
        await picture('hq.img'),
      );
      await run;
      expect(asked, [
        maxres,
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/sddefault.jpg',
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      ]);
      expect(
        decoded(sent.last.extras![breezeCarArtKey] as String),
        endsWith('hq.img'),
      );
    });

    test('a fallback already downloaded is used at once', () async {
      disk['https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'] = await picture(
        'hq.img',
      );
      await steps().run(song('c', maxres), () => true);
      expect(sent, hasLength(1));
      expect(asked, isEmpty);
    });

    test('no cover at all: the waiting picture stays', () async {
      final run = steps().run(song('d', https), () => true);
      await pumpEventQueue();
      downloads[https]!.complete(null);
      await run;
      expect(sent, hasLength(1));
      expect(
        sent.single.extras![breezeCarArtKey],
        contains(breezeWaitingCoverDrawable),
      );
    });

    test('a phone file: its own address, never the waiting picture', () async {
      final path = await picture('local.jpg');
      await steps().run(song('e', Uri.file(path).toString()), () => true);
      expect(sent, hasLength(1));
      expect(decoded(sent.single.extras![breezeCarArtKey] as String), path);
    });

    test('a phone file that is gone: the waiting picture', () async {
      await steps().run(song('f', 'file:///nowhere/x.jpg'), () => true);
      expect(
        sent.single.extras![breezeCarArtKey],
        contains(breezeWaitingCoverDrawable),
      );
    });
  });

  // Breeze 3.1: the rows of the car's lists get a small picture; the song
  // playing still gets its own file at full size (decision 7).
  group('small covers in rows, the full one playing', () {
    test('YouTube frames: the 320 px frame YouTube always makes', () {
      final row = breezeCarArtExtra(Uri.parse(maxres))[breezeCarArtKey]!;
      expect(decoded(row), 'https://i.ytimg.com/vi/dQw4w9WgXcQ/mqdefault.jpg');
      expect(Uri.parse(row).query, isEmpty);
      // No other picture to try: that one always exists.
      expect(breezeArtFallbacks(Uri.parse(decoded(row))), isEmpty);
    });

    test('album art: resized by its server', () {
      final row = breezeCarArtExtra(Uri.parse(https))[breezeCarArtKey]!;
      expect(decoded(row), contains('=w300-h300'));
      final apple = breezeCarArtExtra(
        Uri.parse('https://is1-ssl.mzstatic.com/image/a/600x600bb.jpg'),
      )[breezeCarArtKey]!;
      expect(decoded(apple), endsWith('/300x300bb.jpg'));
    });

    test('anything else: the provider makes a small copy', () {
      final web = Uri.parse(
        breezeCarArtExtra(Uri.parse('https://x.org/a.jpg'))[breezeCarArtKey]!,
      );
      expect(decoded('$web'), 'https://x.org/a.jpg');
      expect(web.queryParameters['s'], '$breezeCarRowArtPixels');
      final file = Uri.parse(
        breezeCarArtExtra(Uri.file('/data/a/cover.png'))[breezeCarArtKey]!,
      );
      expect(file.pathSegments.first, 'f');
      expect(file.queryParameters['s'], '$breezeCarRowArtPixels');
    });

    test('without a size asked, nothing changes', () {
      final full = carArtUri(Uri.parse(maxres))!;
      expect(decoded('$full'), maxres);
      expect(full.query, isEmpty);
    });

    test('the song playing: its downloaded file, full size', () async {
      final dir = await Directory.systemTemp.createTemp('breeze_car_cover');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/a.img')..writeAsBytesSync([1, 2, 3]);
      final sent = <MediaItem>[];
      final item = song('a', maxres);
      // The row's small picture is in the song's extras...
      expect(
        decoded(item.extras![breezeCarArtKey] as String),
        contains('mqdefault'),
      );
      await BreezeNowPlayingArt(
        cached: (uri) async => uri.toString() == maxres ? file.path : null,
        download: (_, _) async => null,
        send: (item) async => sent.add(item),
        extras: (item, file) =>
            breezeNowPlayingCarArt(item, file, fdroid: false),
      ).run(item, () => true);
      // ...the session gets the full picture of this song instead.
      final car = Uri.parse(sent.single.extras![breezeCarArtKey] as String);
      expect(car.pathSegments.first, 'f');
      expect(decoded('$car'), file.path);
      expect(car.queryParameters.containsKey('s'), isFalse);
    });
  });

  group('one picture, one address', () {
    test('another file at the same place is another address', () async {
      final dir = await Directory.systemTemp.createTemp('breeze_car_cover');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/cover.jpg');
      await file.writeAsBytes(List.filled(10, 1));
      final item = song('a', Uri.file(file.path).toString());
      final first = await breezeNowPlayingCarArt(
        item,
        file.path,
        fdroid: false,
      );
      await file.writeAsBytes(List.filled(25, 2));
      final second = await breezeNowPlayingCarArt(
        item,
        file.path,
        fdroid: false,
      );
      expect(first[breezeCarArtKey], isNot(second[breezeCarArtKey]));
      // The provider reads the path only.
      expect(decoded(first[breezeCarArtKey] as String), file.path);
      expect(decoded(second[breezeCarArtKey] as String), file.path);
    });

    test('two songs never share a car address', () {
      final a = breezeCarArtExtra(Uri.parse('https://x.org/a.jpg'));
      final b = breezeCarArtExtra(Uri.parse('https://x.org/b.jpg'));
      expect(a[breezeCarArtKey], isNot(b[breezeCarArtKey]));
    });

    test('fallbacks only for YouTube frames that may be missing', () {
      expect(breezeArtFallbacks(Uri.parse(https)), isEmpty);
      expect(
        breezeArtFallbacks(
          Uri.parse('https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg'),
        ),
        isEmpty,
      );
      expect(
        breezeArtFallbacks(
          Uri.parse(
            'https://i.ytimg.com/vi_webp/dQw4w9WgXcQ/maxresdefault.webp',
          ),
        ).map((u) => u.pathSegments.last),
        ['sddefault.jpg', 'hqdefault.jpg'],
      );
    });
  });
}
