import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';

class _Fake extends OndeaSource {
  const _Fake();
  @override
  String get id => 'fake';
  @override
  Future<String?> streamUrl(String itemId) async =>
      itemId == 'bad' ? 'file:///etc/passwd' : 'https://example.org/$itemId';
}

void main() {
  test('source ids', () {
    final id = ondeaSourceSongId('jellyfin', 'abc:def');
    expect(id, 'src:jellyfin:abc:def');
    expect(isOndeaSourceId(id), isTrue);
    expect(ondeaSourceOf(id), 'jellyfin');
    expect(ondeaSourceItemOf(id), 'abc:def');
    expect(isNotYoutubeSongId('local_1'), isTrue);
    expect(isNotYoutubeSongId('dQw4w9WgXcQ'), isFalse);
    expect(ondeaSourceOf('src:'), isNull);
  });

  test('stream urls come from the registered source, http(s) only', () async {
    registerOndeaSource(const _Fake());
    expect(await ondeaSourceStreamUrl('src:fake:42'), 'https://example.org/42');
    expect(await ondeaSourceStreamUrl('src:fake:bad'), isNull);
    expect(await ondeaSourceStreamUrl('src:other:42'), isNull);
    expect(
      ondeaSourceStreamHeaders({'ytid': 'src:fake:1'}, Uri.parse('http://x/')),
      isNotNull,
    );
    expect(
      ondeaSourceStreamHeaders({'ytid': 'src:fake:1'}, Uri.parse('https://x/')),
      isNull,
    );
  });
}
