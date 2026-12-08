import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lyrics/lyrics_translation.dart';

void main() {
  group('lyrics translation', () {
    test('the button shows for lyrics in another language', () {
      const japanese = ['駄目駄目駄目', '脳みその中から「やめろ馬鹿」と喚くモラリティ'];
      const english = [
        'I know you want me, and I love you so',
        'All the things that we said in the night',
      ];
      const french = [
        'Je ne sais pas pourquoi tu es parti',
        'Dans la nuit, je pense à toi et à nous',
      ];
      expect(lyricsLookForeign(japanese, 'fr'), isTrue);
      expect(lyricsLookForeign(english, 'fr'), isTrue);
      expect(lyricsLookForeign(french, 'fr'), isFalse);
      expect(lyricsLookForeign(english, 'en'), isFalse);
      expect(lyricsLookForeign(['', 'ok'], 'fr'), isFalse);
    });

    test('long lyrics go in several requests, in order', () {
      final lines = List.generate(30, (i) => 'line $i ${'x' * 90}');
      final chunks = chunkLines(lines, maxChars: 500);
      expect(chunks.length, greaterThan(1));
      expect([for (final c in chunks) ...c.lines], lines);
      expect(chunks[1].start, chunks[0].lines.length);
    });

    test('the answer is cut back into lines', () {
      const body =
          '[[["Pas bien\\n","駄目\\n",null],["La morale","モラリティ",null]],null,"ja"]';
      final parsed = parseTranslation(body, 2)!;
      expect(parsed.lines, ['Pas bien', 'La morale']);
      expect(parsed.source, 'ja');
    });
  });
}
