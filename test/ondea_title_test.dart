import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';

void main() {
  String clean(String title, [String? artist]) =>
      cleanTrackTitle(title, artist: artist).title;

  group('noise removed (English)', () {
    const cases = {
      'Blinding Lights (Official Video)': 'Blinding Lights',
      'Blinding Lights (Official Music Video)': 'Blinding Lights',
      'Blinding Lights [Official Music Video]': 'Blinding Lights',
      'Blinding Lights (Official Audio)': 'Blinding Lights',
      'Blinding Lights (Official Lyric Video)': 'Blinding Lights',
      'Blinding Lights (Lyric Video)': 'Blinding Lights',
      'Blinding Lights (Lyrics)': 'Blinding Lights',
      'Blinding Lights [Lyrics]': 'Blinding Lights',
      'Blinding Lights (Audio)': 'Blinding Lights',
      'Blinding Lights [HD]': 'Blinding Lights',
      'Blinding Lights (HQ)': 'Blinding Lights',
      'Blinding Lights (Official 4K Video)': 'Blinding Lights',
      'Blinding Lights [Official HD Music Video]': 'Blinding Lights',
      'Blinding Lights (Official Visualizer)': 'Blinding Lights',
      'Blinding Lights (Visualiser)': 'Blinding Lights',
      'Blinding Lights (Explicit)': 'Blinding Lights',
      'Blinding Lights (Official)': 'Blinding Lights',
      'Blinding Lights (Audio Only)': 'Blinding Lights',
      'Blinding Lights (Official Video with Lyrics)': 'Blinding Lights',
      'Blinding Lights (Lyrics / Letra)': 'Blinding Lights',
      'Blinding Lights | Official Video': 'Blinding Lights',
      'Blinding Lights - Official Music Video': 'Blinding Lights',
      'Blinding Lights // Lyrics': 'Blinding Lights',
      'Blinding Lights Official Video': 'Blinding Lights',
      'Blinding Lights (Official Video) [HD]': 'Blinding Lights',
      '【MV】Blinding Lights': 'Blinding Lights',
      'Blinding Lights (MV)': 'Blinding Lights',
      'Blinding Lights M/V': 'Blinding Lights',
      'Blinding Lights (Prod. by Metro Boomin)': 'Blinding Lights',
      'Blinding Lights #shorts #music': 'Blinding Lights',
      'Blinding Lights (Karaoke)': 'Blinding Lights',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(clean(input), expected));
    });
  });

  group('noise removed (French)', () {
    const cases = {
      'Alors on danse | Clip officiel': 'Alors on danse',
      'Alors on danse (Clip Officiel)': 'Alors on danse',
      'Alors on danse [Clip officiel]': 'Alors on danse',
      'Alors on danse (Vidéo officielle)': 'Alors on danse',
      'Alors on danse (Audio officiel)': 'Alors on danse',
      'Alors on danse (Paroles)': 'Alors on danse',
      'Alors on danse (Paroles / Lyrics)': 'Alors on danse',
      'Alors on danse (Vidéo Lyrics)': 'Alors on danse',
      'Alors on danse - Clip Officiel': 'Alors on danse',
      'Alors on danse (Clip Vidéo)': 'Alors on danse',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(clean(input), expected));
    });
  });

  group('noise removed (Spanish)', () {
    const cases = {
      'Despacito (Video Oficial)': 'Despacito',
      'Despacito (Vídeo Oficial)': 'Despacito',
      'Despacito (Audio Oficial)': 'Despacito',
      'Despacito (Letra)': 'Despacito',
      'Despacito (Letra Oficial)': 'Despacito',
      'Despacito (Con Letra)': 'Despacito',
      'Despacito (Videoclip Oficial)': 'Despacito',
      'Despacito | Video Oficial': 'Despacito',
      'Despacito (Visualizador Oficial)': 'Despacito',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(clean(input), expected));
    });
  });

  group('real information kept', () {
    const cases = {
      "(I Can't Get No) Satisfaction": "(I Can't Get No) Satisfaction",
      "(Sittin' On) The Dock of the Bay": "(Sittin' On) The Dock of the Bay",
      'Hey Jude (Remastered 2015)': 'Hey Jude (Remastered 2015)',
      'Bohemian Rhapsody (Live Aid 1985)': 'Bohemian Rhapsody (Live Aid 1985)',
      'Bad Guy (Live From The Grammys)': 'Bad Guy (Live From The Grammys)',
      'Levitating (Remix)': 'Levitating (Remix)',
      'Levitating (The Blessed Madonna Remix)':
          'Levitating (The Blessed Madonna Remix)',
      'Tu me manques (Version acoustique)': 'Tu me manques (Version acoustique)',
      'Song (Radio Edit)': 'Song (Radio Edit)',
      'Song (Extended Mix)': 'Song (Extended Mix)',
      'Song (Original Mix)': 'Song (Original Mix)',
      "Love Story (Taylor's Version)": "Love Story (Taylor's Version)",
      'Song (Acoustic)': 'Song (Acoustic)',
      'Song (Live)': 'Song (Live)',
      'Song (En Vivo)': 'Song (En Vivo)',
      'Song (Clean)': 'Song (Clean)',
      'Song (Instrumental)': 'Song (Instrumental)',
      'Song (Part 2)': 'Song (Part 2)',
      'Song (Interlude)': 'Song (Interlude)',
      'Song (8D Audio)': 'Song (8D Audio)',
      'Song - Remastered 2011': 'Song - Remastered 2011',
      'Song - Live at Wembley': 'Song - Live at Wembley',
      'Video Games': 'Video Games',
      'Video Killed the Radio Star': 'Video Killed the Radio Star',
      'Audio Video Disco': 'Audio Video Disco',
      'Lyrics': 'Lyrics',
      'HD': 'HD',
      'Ultra Video Mix': 'Ultra Video Mix',
      'Paroles, paroles': 'Paroles, paroles',
      'The Official Song': 'The Official Song',
      'Mr. Brightside': 'Mr. Brightside',
      'Jay-Z': 'Jay-Z',
      'Feat of Clay': 'Feat of Clay',
      'Loft Music': 'Loft Music',
      '99 Luftballons': '99 Luftballons',
      'Song (Music)': 'Song (Music)',
      'Song (Video Games Remix)': 'Song (Video Games Remix)',
      'Hold On, We’re Going Home': 'Hold On, We’re Going Home',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(clean(input), expected));
    });
  });

  group('live and remaster survive the noise around them', () {
    const cases = {
      'Song (Official Live Video)': 'Song (Live)',
      'Song (Live) [Official Video]': 'Song (Live)',
      'Song (Official Video) (Live)': 'Song (Live)',
      'Song (Live at Wembley) [Official Video]': 'Song (Live at Wembley)',
      'Song (Official Video - Live at Wembley)': 'Song (Live at Wembley)',
      'Song (Video Oficial En Vivo)': 'Song (En Vivo)',
      'Song (Remastered 2009) [Official Audio]': 'Song (Remastered 2009)',
      'Song (Official Audio) (Remastered 2009)': 'Song (Remastered 2009)',
      'Song (Official Video Remastered)': 'Song (Remastered)',
      'Song - Live at Wembley Official Video': 'Song - Live at Wembley',
      'Song (Remix) [Official Video]': 'Song (Remix)',
      'Song (X Remix) [Official Audio]': 'Song (X Remix)',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(clean(input), expected));
    });
  });

  group('guest artists', () {
    test('bracketed feat.', () {
      final r = cleanTrackTitle('Song (feat. Drake) [Official Video]');
      expect(r.title, 'Song');
      expect(r.featured, ['Drake']);
    });

    test('ft. with several names', () {
      final r = cleanTrackTitle(
        'Get Lucky (Official Audio) ft. Pharrell Williams, Nile Rodgers',
        artist: 'Daft Punk',
      );
      expect(r.title, 'Get Lucky');
      expect(r.featured, ['Pharrell Williams', 'Nile Rodgers']);
      expect(r.artistLine, 'Daft Punk, Pharrell Williams & Nile Rodgers');
    });

    test('featuring, & and x', () {
      expect(
        cleanTrackTitle('Song featuring A & B').featured,
        ['A', 'B'],
      );
      expect(cleanTrackTitle('Song [ft. A x B]').featured, ['A', 'B']);
      expect(cleanTrackTitle('Song (Feat. A, B and C)').featured, [
        'A',
        'B',
        'C',
      ]);
    });

    test('remix kept, guest split out', () {
      final r = cleanTrackTitle('Despacito (Remix) ft. Justin Bieber');
      expect(r.title, 'Despacito (Remix)');
      expect(r.featured, ['Justin Bieber']);
    });

    test('guest inside the remix group', () {
      final r = cleanTrackTitle('Song (X Remix feat. Y)');
      expect(r.title, 'Song (X Remix)');
      expect(r.featured, ['Y']);
    });

    test('guest written in the artist name', () {
      final r = cleanTrackTitle('Song', artist: 'Main feat. Guest');
      expect(r.artist, 'Main');
      expect(r.featured, ['Guest']);
      expect(r.artistLine, 'Main & Guest');
    });

    test('guest already among the artists is not repeated', () {
      final r = cleanTrackTitle(
        'Get Lucky (feat. Pharrell Williams)',
        artist: 'Daft Punk & Pharrell Williams',
      );
      expect(r.featured, isEmpty);
      expect(r.artistLine, 'Daft Punk & Pharrell Williams');
    });

    test('no guests', () {
      final r = cleanTrackTitle('Song', artist: 'Artist');
      expect(r.featured, isEmpty);
      expect(r.artistLine, 'Artist');
    });
  });

  group('artist prefix and channel names', () {
    test('"Artist - Title" loses the artist', () {
      expect(clean('Daft Punk - Get Lucky', 'Daft Punk'), 'Get Lucky');
      expect(clean('Daft Punk – Get Lucky', 'Daft Punk - Topic'), 'Get Lucky');
      expect(clean('DAFT PUNK - Get Lucky (Official Video)', 'Daft Punk'),
          'Get Lucky');
    });

    test('another prefix stays', () {
      expect(clean('Intro - Get Lucky', 'Daft Punk'), 'Intro - Get Lucky');
    });

    test('artist named after the separator goes', () {
      expect(clean('Alors on danse | Stromae', 'Stromae'), 'Alors on danse');
    });

    test('"Artist ft. Guest - Title"', () {
      final r = cleanTrackTitle('Main ft. Guest - Song', artist: 'Main');
      expect(r.title, 'Song');
      expect(r.featured, ['Guest']);
    });

    test('channel names', () {
      expect(cleanArtistName('Adele - Topic'), 'Adele');
      expect(cleanArtistName('Adele-Topic'), 'Adele');
      expect(cleanArtistName('AdeleVEVO'), 'Adele');
      expect(cleanArtistName('Adele VEVO'), 'Adele');
      expect(cleanArtistName('Stromae Officiel'), 'Stromae');
      expect(cleanArtistName('Official Hige Dandism'), 'Official Hige Dandism');
      expect(cleanArtistName('Topic'), 'Topic');
      expect(cleanArtistName('Vevo'), 'Vevo');
    });
  });

  group('robustness', () {
    test('never empty', () {
      expect(clean('(Official Video)'), '(Official Video)');
      expect(clean('Official Video'), 'Official Video');
      expect(clean(''), '');
    });

    test('HTML entities decoded', () {
      expect(clean('Rock &amp; Roll (Official Video)'), 'Rock & Roll');
      expect(clean('Don&#39;t Stop'), "Don't Stop");
    });

    test('extra spaces and broken brackets', () {
      expect(clean('  Song   (Official Video  '), 'Song');
      expect(clean('Song  [HD]  '), 'Song');
    });

    test('idempotent', () {
      for (final title in [
        'Song (Live) [Official Video]',
        "(I Can't Get No) Satisfaction",
        'Song (feat. A) | Clip officiel',
      ]) {
        final once = clean(title);
        expect(clean(once), once);
      }
    });
  });

  group('helpers', () {
    test('joinArtistNames', () {
      expect(joinArtistNames(['A']), 'A');
      expect(joinArtistNames(['A', 'B']), 'A & B');
      expect(joinArtistNames(['A', 'B', 'C']), 'A, B & C');
      expect(joinArtistNames(['A', '', 'a', 'B']), 'A & B');
    });

    test('normalizeForMatch', () {
      expect(normalizeForMatch('Beyoncé'), 'beyonce');
      expect(normalizeForMatch("Don't Stop Me Now!"), 'dont stop me now');
      expect(normalizeForMatch('Simon & Garfunkel'), 'simon and garfunkel');
      expect(normalizeForMatch('  AC/DC  '), 'ac dc');
    });

    test('foldText', () {
      expect(foldText('Vídeo Oficial'), 'video oficial');
      expect(foldText('Œuvre ÇA'), 'oeuvre ca');
    });
  });
}
