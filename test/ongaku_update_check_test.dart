import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart';

void main() {
  Map<String, Object?> apk({
    String package = 'dev.orikami.breeze',
    List<String> signers = const ['aa'],
    int code = 2010,
    String sha = 'abc',
  }) => {
    'package': package,
    'installedPackage': 'dev.orikami.breeze',
    'signers': signers,
    'installedSigners': ['aa'],
    'versionCode': code,
    'sha256': sha,
  };

  test('a newer Breeze with the same key can be installed', () {
    expect(ongakuUpdateProblem(apk(), currentCode: 2000), isNull);
    expect(
      ongakuUpdateProblem(apk(), currentCode: 2000, expectedSha256: 'ABC'),
      isNull,
    );
  });

  test('2.3 has its own app id; the previous Breeze is another app', () {
    expect(androidApplicationId, 'dev.orikami.breeze');
    expect(previousAndroidApplicationId, 'com.orikami.breeze');
    // A newer 2.3.x updates 2.3 as usual: same id, higher code.
    expect(ongakuUpdateProblem(apk(code: 2310), currentCode: 2300), isNull);
    // Breeze 2.2 (old id) is refused the new APK: Android could not
    // install it over the old app.
    final fromOld = apk(code: 2300)
      ..['installedPackage'] = previousAndroidApplicationId;
    expect(ongakuUpdateProblem(fromOld, currentCode: 2200), isNotNull);
  });

  test('anything else is refused', () {
    expect(
      ongakuUpdateProblem(apk(package: 'other.app'), currentCode: 2000),
      isNotNull,
    );
    expect(
      ongakuUpdateProblem(apk(signers: ['bb']), currentCode: 2000),
      isNotNull,
    );
    expect(ongakuUpdateProblem(apk(signers: []), currentCode: 2000), isNotNull);
    expect(ongakuUpdateProblem(apk(code: 2000), currentCode: 2000), isNotNull);
    expect(
      ongakuUpdateProblem(apk(), currentCode: 2000, expectedSha256: 'def'),
      isNotNull,
    );
  });
}
