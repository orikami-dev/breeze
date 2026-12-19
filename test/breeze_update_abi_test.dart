// Breeze 3.0.3 (compat), 3.1 (two APKs): the updater picks the APK by the
// ABI the app runs as, not by the kernel's name (`uname -m` says aarch64 on
// many TV boxes whose system is 32-bit only), and each ABI gets its own
// link, SHA-256 and size.

import 'dart:convert';
import 'dart:ffi' show Abi;

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/maj/update_check.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart' show ondeaUpdateApk;

const _base = 'https://github.com/orikami-dev/breeze/releases/download/v9.0.0';
final _sha64 = 'a' * 64;
final _sha32 = 'b' * 64;

/// A check.json for a release with both APKs (plain JSON maps).
Map<String, dynamic> _both() => json.decode(
  json.encode({
    'version': '9.0.0',
    'url': '$_base/Breeze.apk',
    'sha256': _sha64,
    'size': 15673290,
    'apks': {
      'arm64-v8a': {
        'url': '$_base/Breeze.apk',
        'sha256': _sha64,
        'size': 15673290,
      },
      'armeabi-v7a': {
        'url': '$_base/Breeze-armeabi-v7a.apk',
        'sha256': _sha32,
        'size': 14200000,
      },
    },
  }),
) as Map<String, dynamic>;

void main() {
  test('the app\'s ABI under Android\'s names', () {
    expect(breezeCurrentAbi(Abi.androidArm64), 'arm64-v8a');
    expect(breezeCurrentAbi(Abi.androidArm), 'armeabi-v7a');
    expect(breezeCurrentAbi(Abi.androidX64), 'x86_64');
    expect(breezeCurrentAbi(Abi.androidIA32), 'x86');
    expect(breezeCurrentAbi(Abi.linuxArm64), isNull);
    expect(breezeCurrentAbi(Abi.linuxX64), isNull);
  });

  test('each ABI gets its own link, SHA-256 and size', () {
    final info = parseBreezeUpdateCheck(json.encode(_both()))!;
    final arm64 = info.apkFor(breezeCurrentAbi(Abi.androidArm64))!;
    expect('${arm64.url}', '$_base/Breeze.apk');
    expect(arm64.sha256, _sha64);
    expect(arm64.size, 15673290);
    final arm32 = info.apkFor(breezeCurrentAbi(Abi.androidArm))!;
    expect('${arm32.url}', '$_base/Breeze-armeabi-v7a.apk');
    expect(arm32.sha256, _sha32);
    expect(arm32.size, 14200000);
    // No APK is built for x86: nothing rather than a file that cannot run.
    expect(info.apkFor(breezeCurrentAbi(Abi.androidX64)), isNull);
    expect(info.apkFor(breezeCurrentAbi(Abi.androidIA32)), isNull);
  });

  test('a release with the arm64 APK only offers nothing to a 32-bit copy', () {
    final one = _both()..remove('apks');
    final info = parseBreezeUpdateCheck(json.encode(one))!;
    final arm64 = info.apkFor('arm64-v8a')!;
    expect('${arm64.url}', '$_base/Breeze.apk');
    expect(arm64.sha256, _sha64);
    expect(arm64.size, 15673290);
    expect(info.apkFor('armeabi-v7a'), isNull);
    // Only arm64 listed: the same.
    final listed = _both();
    (listed['apks']! as Map).remove('armeabi-v7a');
    expect(
      parseBreezeUpdateCheck(json.encode(listed))!.apkFor('armeabi-v7a'),
      isNull,
    );
  });

  test('arm64 without its entry reads the fields of before 3.1', () {
    final file = _both();
    (file['apks']! as Map).remove('arm64-v8a');
    final info = parseBreezeUpdateCheck(json.encode(file))!;
    expect('${info.apkFor('arm64-v8a')!.url}', '$_base/Breeze.apk');
    expect(info.apkFor('arm64-v8a')!.size, 15673290);
    // An old file with `arm64url`: that link and its checksum on arm64,
    // and no size (the file's size is the main link's).
    final old = parseBreezeUpdateCheck(
      json.encode({
        'version': '9.0.0',
        'url': '$_base/Other.apk',
        'sha256': _sha32,
        'size': 5,
        'arm64url': '$_base/Breeze.apk',
        'arm64sha256': _sha64,
      }),
    )!;
    final apk = old.apkFor('arm64-v8a')!;
    expect('${apk.url}', '$_base/Breeze.apk');
    expect(apk.sha256, _sha64);
    expect(apk.size, isNull);
    expect(old.apkFor('armeabi-v7a'), isNull);
  });

  test('the per-ABI files survive the app\'s state', () {
    final info = parseBreezeUpdateCheck(json.encode(_both()))!;
    final again = breezeUpdateInfoFrom(
      json.decode(json.encode(info.toJson())),
    )!;
    expect(again.apks.keys, ['arm64-v8a', 'armeabi-v7a']);
    expect(again.apkFor('armeabi-v7a')!.sha256, _sha32);
    expect(again.apkFor('armeabi-v7a')!.size, 14200000);
    expect(again.toJson(), info.toJson());
  });

  test('a bad link in `apks` refuses the file; bad extras are dropped', () {
    for (final bad in [
      'http://github.com/orikami-dev/breeze/releases/download/v9/B.apk',
      'https://example.com/Breeze-armeabi-v7a.apk',
      'https://github.com:8443/orikami-dev/breeze/B.apk',
      42,
      '',
    ]) {
      final file = _both();
      ((file['apks']! as Map)['armeabi-v7a'] as Map)['url'] = bad;
      expect(parseBreezeUpdateCheck(json.encode(file)), isNull, reason: '$bad');
    }
    final file = _both();
    final apks = file['apks']! as Map;
    (apks['armeabi-v7a'] as Map)
      ..['sha256'] = 'zz'
      ..['size'] = -4;
    apks['not an abi!'] = {'url': 'https://example.com/x.apk'};
    apks['x86'] = 'text';
    apks['mips'] = {'sha256': _sha32};
    final info = parseBreezeUpdateCheck(json.encode(file))!;
    expect(info.apks.keys, ['arm64-v8a', 'armeabi-v7a']);
    expect(info.apkFor('armeabi-v7a')!.sha256, isNull);
    expect(info.apkFor('armeabi-v7a')!.size, isNull);
    // `apks` of another shape is ignored, never a crash.
    for (final shape in [
      [1, 2],
      'text',
      7,
      null,
    ]) {
      final other = _both()..['apks'] = shape;
      expect(
        parseBreezeUpdateCheck(json.encode(other))!.apkFor('arm64-v8a'),
        isNotNull,
      );
    }
  });

  test('Musify\'s dialog follows the same rule', () {
    final check = _both();
    expect(
      '${ondeaUpdateApk(check, abi: 'armeabi-v7a')!.url}',
      '$_base/Breeze-armeabi-v7a.apk',
    );
    expect(ondeaUpdateApk(check, abi: 'armeabi-v7a')!.sha256, _sha32);
    expect(ondeaUpdateApk(check, abi: 'arm64-v8a')!.sha256, _sha64);
    expect(ondeaUpdateApk(check..remove('apks'), abi: 'armeabi-v7a'), isNull);
  });
}
