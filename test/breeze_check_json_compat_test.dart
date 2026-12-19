// Breeze 3.1: two APKs (arm64 and 32-bit ARM) and one check.json that every
// published version still reads correctly.
//
// What each version does with the file is not guessed: the parsers under
// test/legacy_updaters/ are the published files themselves (git blobs named
// in their headers, the same from 2.3.0 to 3.0.2, then 3.0.3), and the few
// lines that choose the link, the checksum and the size are copied below
// from lib/ongaku/maj/update_flow.dart and update_service.dart as published
// (blob 4c0d173897, the same in every version from 2.3.0 to 3.0.3).
//
// The check.json under test is the one scripts/make_check_json.sh writes
// (the script itself runs here, on two stand-in files).

import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/maj/update_check.dart';

import 'legacy_updaters/v2_3_0_to_3_0_2/update_check.dart' as v230;
import 'legacy_updaters/v3_0_3/update_check.dart' as v303;

/// What an old version ends up with: the link it downloads, the SHA-256
/// the downloaded file must have, the size the download must have (null:
/// not checked) and the size its pop-up shows.
typedef _Pick = ({Uri? url, String? sha256, int? mustBe, int? shown});

/// Breeze 2.3.0 → 3.0.2, `BreezeUpdateFlow.start` and `_isArm64`:
///
/// ```dart
/// final arm64 = await isArm64();   // (await getCPUArchitecture())
///                                  //   .contains('aarch64'), false on error
/// final url = info.downloadUrl(arm64: arm64);
/// sha = info.expectedSha256(arm64: arm64);
/// ... expectedSize: arm64 && info.arm64Url != null ? null : info.size,
/// ```
_Pick _pick230(String body, {required String? unameM}) {
  final info = v230.parseBreezeUpdateCheck(body)!;
  final arm64 = unameM != null && unameM.contains('aarch64');
  return (
    url: info.downloadUrl(arm64: arm64),
    sha256: info.expectedSha256(arm64: arm64),
    mustBe: arm64 && info.arm64Url != null ? null : info.size,
    shown: info.size,
  );
}

/// Breeze 3.0.3: the same lines, `isArm64` being
/// `BreezeUpdateInfo.runsArm64()` (the app's own ABI).
_Pick _pick303(String body, {required Abi abi}) {
  final info = v303.parseBreezeUpdateCheck(body)!;
  final arm64 = v303.BreezeUpdateInfo.runsArm64(abi);
  return (
    url: info.downloadUrl(arm64: arm64),
    sha256: info.expectedSha256(arm64: arm64),
    mustBe: arm64 && info.arm64Url != null ? null : info.size,
    shown: info.size,
  );
}

/// Musify's dialog as published from 2.3.0 to 3.0.3 (only reachable when
/// « Vérifier au démarrage » was never chosen): `getDownloadUrl` of
/// lib/services/update_manager.dart (blob 93d3fb3a8d) then `_offerUpdate`
/// of lib/ongaku/services/ongaku_updates.dart (blob 14ff3b55a4):
///
/// ```dart
/// final url = cpuArchitecture == 'aarch64'
///     ? map[downloadUrlArm64Key].toString()
///     : map[downloadUrlKey].toString();
/// ...
/// final url = ondeaHttpsUri(await getDownloadUrl(check));
/// if (url == null) return true;          // nothing downloaded
/// final arm64 = (await getCPUArchitecture()).contains('aarch64');
/// final expected = (arm64 ? check['arm64sha256'] : null) ?? check['sha256'];
/// ```
({Uri? url, String? sha256}) _pickMusifyDialog(
  String body, {
  required String unameM,
}) {
  final map = json.decode(body) as Map<String, dynamic>;
  final link = unameM == 'aarch64'
      ? map['arm64url'].toString()
      : map['url'].toString();
  final url = Uri.tryParse(link);
  final https = url != null && url.scheme == 'https' && url.host.isNotEmpty
      ? url
      : null;
  final arm64 = unameM.contains('aarch64');
  final expected = (arm64 ? map['arm64sha256'] : null) ?? map['sha256'];
  return (url: https, sha256: https == null ? null : expected?.toString());
}

void main() {
  late Directory dir;
  late File arm64Apk;
  late File arm32Apk;
  late String arm64Sha;
  late String arm32Sha;
  late int arm64Size;
  late int arm32Size;
  late String notesPath;
  late String both;
  late String single;

  const base = 'https://github.com/orikami-dev/breeze/releases/download/v3.1.0';

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('breeze_check_');
    // Stand-ins: two little zips with native code for one ABI each (the
    // script hashes and measures the files, and checks their ABI).
    File apk(String name, String abi, int fill) {
      final file = File('${dir.path}/$name');
      const script =
          'import sys, zipfile\n'
          'z = zipfile.ZipFile(sys.argv[1], "w")\n'
          'z.writestr("lib/" + sys.argv[2] + "/libapp.so", "x" * int(sys.argv[3]))\n'
          'z.writestr("classes.dex", "dex")\n'
          'z.close()';
      final made = Process.runSync('python3', [
        '-I',
        '-c',
        script,
        file.path,
        abi,
        '$fill',
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      return file;
    }

    arm64Apk = apk('Breeze.apk', 'arm64-v8a', 4099);
    arm32Apk = apk('Breeze-armeabi-v7a.apk', 'armeabi-v7a', 3001);
    arm64Size = arm64Apk.lengthSync();
    arm32Size = arm32Apk.lengthSync();
    arm64Sha = sha256.convert(arm64Apk.readAsBytesSync()).toString();
    arm32Sha = sha256.convert(arm32Apk.readAsBytesSync()).toString();
    final notes = File('${dir.path}/3.1.0.md')
      ..writeAsStringSync(
        '# Breeze 3.1.0\n\n## Français\n- Version 32 bits\n\n'
        '## English\n- 32-bit version\n',
      );
    notesPath = notes.path;
    String make(List<String> apks, String out) {
      final result = Process.runSync('bash', [
        'scripts/make_check_json.sh',
        apks.first,
        '3.1.0',
        notes.path,
        '${dir.path}/$out',
        ...apks.skip(1),
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return File('${dir.path}/$out').readAsStringSync();
    }

    both = make([arm64Apk.path, arm32Apk.path], 'both.json');
    single = make([arm64Apk.path], 'single.json');
  });

  tearDownAll(() => dir.deleteSync(recursive: true));

  test('the file written for two APKs: the old fields are the arm64 APK', () {
    final map = json.decode(both) as Map<String, dynamic>;
    expect(map['version'], '3.1.0');
    expect(map['url'], '$base/Breeze.apk');
    expect(map['sha256'], arm64Sha);
    expect(map['size'], arm64Size);
    expect(map.containsKey('arm64url'), isFalse);
    expect(map.containsKey('arm64sha256'), isFalse);
    expect(map['apks'], {
      'arm64-v8a': {
        'url': '$base/Breeze.apk',
        'sha256': arm64Sha,
        'size': arm64Size,
      },
      'armeabi-v7a': {
        'url': '$base/Breeze-armeabi-v7a.apk',
        'sha256': arm32Sha,
        'size': arm32Size,
      },
    });
  });

  test('with one APK the file is what it was before 3.1', () {
    final map = json.decode(single) as Map<String, dynamic>;
    expect(map.keys.toList(), [
      'version',
      'url',
      'sha256',
      'size',
      'date',
      'major',
      'notes',
      'announcementurl',
    ]);
    // And the two-APK file only adds `apks` to it.
    final two = json.decode(both) as Map<String, dynamic>;
    expect(two.keys.toSet().difference(map.keys.toSet()), {'apks'});
    expect(two..remove('apks'), map);
  });

  test('swapped or wrong APKs are refused by the script', () {
    ProcessResult run(String first, [String? second]) =>
        Process.runSync('bash', [
          'scripts/make_check_json.sh',
          first,
          '3.1.0',
          notesPath,
          '${dir.path}/refused.json',
          ?second,
        ]);
    expect(run(arm32Apk.path, arm64Apk.path).exitCode, 1);
    expect(run(arm32Apk.path).exitCode, 1);
    expect(run(arm64Apk.path, arm64Apk.path).exitCode, 1);
    expect(run(notesPath).exitCode, isNot(0));
    expect(File('${dir.path}/refused.json').existsSync(), isFalse);
  });

  group('every published version gets the arm64 APK from the two-APK file', () {
    void expectArm64(_Pick pick, String who) {
      expect('${pick.url}', '$base/Breeze.apk', reason: who);
      expect(pick.sha256, arm64Sha, reason: who);
      // The size, where the version checks or shows it, is that file's.
      expect(pick.mustBe, arm64Size, reason: who);
      expect(pick.shown, arm64Size, reason: who);
    }

    test('2.3.0, 2.4.0, 2.5.0, 3.0.0, 3.0.1, 3.0.2 (uname -m)', () {
      // What `uname -m` can answer on a phone that runs an arm64 app, a
      // failure of the command (null), and the names a 64-bit kernel takes
      // for a 32-bit process, should one of them ever show.
      for (final uname in ['aarch64', null, '', 'armv8l', 'armv7l', 'x86_64']) {
        expectArm64(_pick230(both, unameM: uname), 'uname -m: $uname');
      }
    });

    test('3.0.3 (the app\'s ABI)', () {
      expectArm64(_pick303(both, abi: Abi.androidArm64), '3.0.3 arm64');
      // 3.0.3 exists as arm64 only; whatever it believed, it would land on
      // the arm64 file all the same.
      for (final abi in [Abi.androidArm, Abi.androidX64, Abi.androidIA32]) {
        expectArm64(_pick303(both, abi: abi), '3.0.3 $abi');
      }
    });

    test('the same from the one-APK file (unchanged since 2.3.0)', () {
      expectArm64(_pick230(single, unameM: 'aarch64'), '≤ 3.0.2');
      expectArm64(_pick230(single, unameM: null), '≤ 3.0.2, uname fails');
      expectArm64(_pick303(single, abi: Abi.androidArm64), '3.0.3');
    });

    test('Musify\'s old dialog never takes the 32-bit APK either', () {
      // On arm64 it reads `arm64url`, which the file does not write: it
      // downloads nothing, exactly as with the files published so far.
      final arm64 = _pickMusifyDialog(both, unameM: 'aarch64');
      expect(arm64.url, isNull);
      // Any other answer of `uname -m` reads `url`: the arm64 APK.
      final other = _pickMusifyDialog(both, unameM: 'armv8l');
      expect('${other.url}', '$base/Breeze.apk');
      expect(other.sha256, arm64Sha);
    });

    test('no published version can reach the 32-bit link', () {
      // Nothing an old parser keeps of the file names it.
      for (final info in [
        v230.parseBreezeUpdateCheck(both)!.toJson(),
        v303.parseBreezeUpdateCheck(both)!.toJson(),
      ]) {
        expect(json.encode(info), isNot(contains('armeabi-v7a')));
      }
    });
  });

  group('Breeze 3.1', () {
    test('a 32-bit copy takes the 32-bit APK, with its SHA-256 and size', () {
      final info = parseBreezeUpdateCheck(both)!;
      final apk = info.apkFor(breezeCurrentAbi(Abi.androidArm))!;
      expect('${apk.url}', '$base/Breeze-armeabi-v7a.apk');
      expect(apk.sha256, arm32Sha);
      expect(apk.size, arm32Size);
    });

    test('an arm64 copy takes the arm64 APK', () {
      final info = parseBreezeUpdateCheck(both)!;
      final apk = info.apkFor(breezeCurrentAbi(Abi.androidArm64))!;
      expect('${apk.url}', '$base/Breeze.apk');
      expect(apk.sha256, arm64Sha);
      expect(apk.size, arm64Size);
    });

    test('from the one-APK file: arm64 as before, nothing for 32-bit', () {
      final info = parseBreezeUpdateCheck(single)!;
      final apk = info.apkFor(breezeAbiArm64)!;
      expect('${apk.url}', '$base/Breeze.apk');
      expect(apk.sha256, arm64Sha);
      expect(apk.size, arm64Size);
      expect(info.apkFor(breezeAbiArm32), isNull);
    });

    test('the file published for 3.0.3 still reads', () {
      // Its fields, as scripts/make_check_json.sh wrote them then.
      final info = parseBreezeUpdateCheck(
        json.encode({
          'version': '3.0.3',
          'url': 'https://github.com/orikami-dev/breeze/releases/download/v3.0.3/Breeze.apk',
          'sha256': 'c' * 64,
          'size': 15673290,
          'date': '2026-12-19',
          'major': false,
          'notes': {
            'fr': ['Audit'],
            'en': ['Audit'],
          },
          'announcementurl': null,
        }),
      )!;
      expect(info.apkFor(breezeAbiArm64)!.size, 15673290);
      expect(info.apkFor(breezeAbiArm64)!.sha256, 'c' * 64);
      expect(info.apkFor(breezeAbiArm32), isNull);
    });
  });

  test('the frozen parsers are the published files', () {
    // Checked against git when the history is at hand (skipped in an
    // export without it).
    String? blob(String id) {
      try {
        final r = Process.runSync('git', ['cat-file', 'blob', id]);
        return r.exitCode == 0 ? r.stdout as String : null;
      } catch (_) {
        return null;
      }
    }

    String body(String text) => text
        .split('\n')
        .where((l) => !l.startsWith('import ') && !l.startsWith('    show '))
        .skipWhile((l) => l.startsWith('//') || l.isEmpty)
        .join('\n');

    final copies = {
      '6f71667ee7': 'test/legacy_updaters/v2_3_0_to_3_0_2/update_check.dart',
      'e5b3288b4c': 'test/legacy_updaters/v3_0_3/update_check.dart',
    };
    var checked = 0;
    for (final entry in copies.entries) {
      final published = blob(entry.key);
      if (published == null) continue;
      expect(
        body(File(entry.value).readAsStringSync()),
        body(published),
        reason: entry.value,
      );
      checked++;
    }
    if (checked == 0) markTestSkipped('no git history here');
  });
}
