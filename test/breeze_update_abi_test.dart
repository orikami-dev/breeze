// Breeze 3.0.3 (compat): the updater picks the APK by the ABI the app runs
// as, not by the kernel's name (`uname -m` says aarch64 on many TV boxes
// whose system is 32-bit only).

import 'dart:ffi' show Abi;

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/maj/update_check.dart';

void main() {
  test('only an arm64 process takes the arm64 APK', () {
    expect(BreezeUpdateInfo.runsArm64(Abi.androidArm64), isTrue);
    expect(BreezeUpdateInfo.runsArm64(Abi.androidArm), isFalse);
    expect(BreezeUpdateInfo.runsArm64(Abi.androidX64), isFalse);
    expect(BreezeUpdateInfo.runsArm64(Abi.androidIA32), isFalse);
    expect(BreezeUpdateInfo.runsArm64(Abi.linuxArm64), isFalse);
  });

  test('a 32-bit copy gets the main link, an arm64 one the arm64 link', () {
    final info = parseBreezeUpdateCheck(
      '{"version":"9.0.0",'
      '"url":"https://github.com/orikami-dev/breeze/releases/download/v9.0.0/Breeze-armeabi-v7a.apk",'
      '"arm64url":"https://github.com/orikami-dev/breeze/releases/download/v9.0.0/Breeze.apk"}',
    );
    expect(info, isNotNull);
    final arm = info!.downloadUrl(
      arm64: BreezeUpdateInfo.runsArm64(Abi.androidArm),
    );
    final arm64 = info.downloadUrl(
      arm64: BreezeUpdateInfo.runsArm64(Abi.androidArm64),
    );
    expect('$arm', endsWith('Breeze-armeabi-v7a.apk'));
    expect('$arm64', endsWith('/Breeze.apk'));
  });
}
