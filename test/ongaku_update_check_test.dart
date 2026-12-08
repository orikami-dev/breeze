import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/services/ongaku_updates.dart';

void main() {
  Map<String, Object?> apk({
    String package = 'com.orikami.breeze',
    List<String> signers = const ['aa'],
    int code = 2010,
    String sha = 'abc',
  }) => {
    'package': package,
    'installedPackage': 'com.orikami.breeze',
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

  test('Ongaku 1.3 accepts Breeze 2.0: same app id, higher code', () {
    expect(androidApplicationId, 'com.orikami.breeze');
    expect(
      ongakuUpdateProblem(apk(code: ongakuVersionCode), currentCode: 1330),
      isNull,
    );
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
