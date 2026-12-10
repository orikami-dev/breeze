// Breeze 2.5: tiny audio files made in the tests (no binary fixture in the
// repository): a few MPEG frames behind an ID3 tag, a FLAC header.

import 'dart:convert';
import 'dart:typed_data';

/// A JPEG header of 2 × 1 pixels (enough for a tag, not for a screen).
Uint8List tinyJpeg() => Uint8List.fromList([
  0xFF, 0xD8, //
  0xFF, 0xE0, 0x00, 0x04, 0x4A, 0x46, //
  0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x01, 0x00, 0x02, 0x03, //
  0x01, 0x11, 0x00, 0x02, 0x11, 0x00, 0x03, 0x11, 0x00, //
  0xFF, 0xD9,
]);

List<int> _synchsafe(int v) => [
  (v >> 21) & 0x7F,
  (v >> 14) & 0x7F,
  (v >> 7) & 0x7F,
  v & 0x7F,
];

List<int> _be32(int v) => [
  (v >> 24) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 8) & 0xFF,
  v & 0xFF,
];

List<int> _le32(int v) => [
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];

/// 100 MPEG-1 Layer III frames, 32 kbit/s, 44.1 kHz, mono: about 2.6 s.
Uint8List mpegFrames({int count = 100}) {
  final out = BytesBuilder();
  for (var i = 0; i < count; i++) {
    final frame = Uint8List(104);
    frame.setAll(0, [0xFF, 0xFB, 0x10, 0xC4]);
    for (var j = 4; j < frame.length; j++) {
      frame[j] = (i * 7 + j) & 0x7F;
    }
    out.add(frame);
  }
  return out.toBytes();
}

/// An MP3 with an ID3v2.[id3Major] tag (none when null): title, artist,
/// album, composer and lyrics; a front and a back cover when asked.
Uint8List mp3Fixture({
  required int? id3Major,
  int? forceMajor,
  int flags = 0,
  bool withBackCover = false,
}) {
  final audio = mpegFrames();
  if (id3Major == null) return audio;
  List<int> frame(String id, List<int> data) => [
    ...ascii.encode(id),
    ...(id3Major == 4 ? _synchsafe(data.length) : _be32(data.length)),
    0,
    0,
    ...data,
  ];
  List<int> text(String id, String value) =>
      frame(id, [0, ...latin1.encode(value)]);
  List<int> picture(int type, List<int> bytes) =>
      frame('APIC', [0, ...ascii.encode('image/jpeg'), 0, type, 0, ...bytes]);
  final body = <int>[
    ...text('TIT2', 'Ancien titre'),
    ...text('TPE1', 'Ancien artiste'),
    ...text('TALB', 'Ancien album'),
    ...text('TCOM', 'Compositeur'),
    ...frame('USLT', [
      0,
      ...ascii.encode('fra'),
      0,
      ...ascii.encode('Des paroles'),
    ]),
    if (withBackCover) ...picture(3, [0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]),
    if (withBackCover) ...picture(4, [0xFF, 0xD8, 4, 5, 6, 7, 0xFF, 0xD9]),
    ...List.filled(64, 0), // padding
  ];
  return Uint8List.fromList([
    ...ascii.encode('ID3'),
    forceMajor ?? id3Major,
    0,
    flags,
    ..._synchsafe(body.length),
    ...body,
    ...audio,
  ]);
}

/// A FLAC of 3 s (44.1 kHz, stereo, 16 bit) with a Vorbis comment
/// (title, ReplayGain, lyrics) and fake frames after it.
Uint8List flacFixture() {
  final info = Uint8List(34);
  info.setAll(0, [0x10, 0x00, 0x10, 0x00]); // block sizes 4096
  // sample rate 44100 (20 bits) | channels-1 = 1 (3) | bps-1 = 15 (5) |
  // total samples (36 bits).
  const rate = 44100;
  const total = rate * 3;
  final packed =
      (BigInt.from(rate) << 44) |
      (BigInt.from(1) << 41) |
      (BigInt.from(15) << 36) |
      BigInt.from(total);
  for (var i = 0; i < 8; i++) {
    info[10 + i] = ((packed >> (56 - 8 * i)) & BigInt.from(0xFF)).toInt();
  }
  final vendor = utf8.encode('reference libFLAC 1.4.3 20230623');
  final comments = [
    'TITLE=Ancien titre',
    'ARTIST=Ancien artiste',
    'REPLAYGAIN_TRACK_GAIN=-6.5 dB',
    'LYRICS=Des paroles',
  ].map(utf8.encode).toList();
  final vorbis = <int>[
    ..._le32(vendor.length),
    ...vendor,
    ..._le32(comments.length),
    for (final c in comments) ...[..._le32(c.length), ...c],
  ];
  List<int> block(int type, List<int> data, {bool last = false}) => [
    (last ? 0x80 : 0) | type,
    (data.length >> 16) & 0xFF,
    (data.length >> 8) & 0xFF,
    data.length & 0xFF,
    ...data,
  ];
  final frames = [
    for (var i = 0; i < 2048; i++) i == 0 ? 0xFF : (i == 1 ? 0xF8 : i & 0xFF),
  ];
  return Uint8List.fromList([
    ...ascii.encode('fLaC'),
    ...block(0, info),
    ...block(4, vorbis),
    ...block(1, List.filled(256, 0), last: true),
    ...frames,
  ]);
}
