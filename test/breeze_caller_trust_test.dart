import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Breeze 3.1: one rule for « who is a real media client ». The media
/// browser service (audio_service's OndeaCallerCheck.java) and the artwork
/// provider (ongaku_android's CarArtTrust.kt) keep the same table of known
/// clients and their makers' release keys; they cannot share code (Java
/// fork, Kotlin plugin), so this test reads both files.
void main() {
  const javaPath =
      'packages/audio_service/android/src/main/java/com/ryanheise/'
      'audioservice/OndeaCallerCheck.java';
  const kotlinPath =
      'packages/ongaku_android/android/src/main/kotlin/dev/orikami/breeze/'
      'platform/CarArtTrust.kt';

  final hash = RegExp('"([0-9a-f]{64})"');

  Map<String, Set<String>> javaTable(String source) {
    final start = source.indexOf('String[][] PINNED = {');
    final end = source.indexOf('};', start);
    expect(start, greaterThan(0), reason: 'PINNED table not found');
    final body = source.substring(start, end);
    final rows = RegExp(
      r'\{\s*"([a-z0-9_.]+)"((?:\s*,\s*"[0-9a-f]{64}")*)\s*\}',
    );
    return {
      for (final row in rows.allMatches(body))
        row[1]!: {for (final h in hash.allMatches(row[2]!)) h[1]!},
    };
  }

  Map<String, Set<String>> kotlinTable(String source) {
    final start = source.indexOf(
      'RELEASE_KEYS: Map<String, Set<String>> = mapOf(',
    );
    expect(start, greaterThan(0), reason: 'RELEASE_KEYS table not found');
    final end = source.indexOf('\n    )', start);
    final body = source.substring(start, end);
    final rows = RegExp(
      r'"([a-z0-9_.]+)" to (?:emptySet\(\)|setOf\(([^)]*)\))',
    );
    return {
      for (final row in rows.allMatches(body))
        row[1]!: {for (final h in hash.allMatches(row[2] ?? '')) h[1]!},
    };
  }

  test('the browser and the artwork provider know the same clients', () {
    final java = javaTable(File(javaPath).readAsStringSync());
    final kotlin = kotlinTable(File(kotlinPath).readAsStringSync());
    expect(kotlin, isNotEmpty);
    expect(kotlin.keys, contains('com.google.android.projection.gearhead'));
    expect(
      kotlin['com.google.android.projection.gearhead'],
      hasLength(2),
      reason: 'Android Auto and its rotated key',
    );
    expect(java, kotlin);
  });

  test('the browser still trusts the system and Google-signed apps', () {
    final java = File(javaPath).readAsStringSync();
    expect(
      java,
      contains('FLAG_SYSTEM | ApplicationInfo.FLAG_UPDATED_SYSTEM_APP'),
    );
    expect(java, contains('signedLikeGoogleServices(packageName)'));
    expect(java, contains('hasPinnedKey(packageName)'));
  });

  test('a table that differs is caught', () {
    final kotlin = kotlinTable(File(kotlinPath).readAsStringSync());
    final java = javaTable(
      File(javaPath).readAsStringSync().replaceFirst(
        '"fdb00c43dbde8b51cb312aa81d3b5fa17713adb94b28f598d77f8eb89daceedf",',
        '',
      ),
    );
    expect(java, isNot(kotlin));
  });
}
