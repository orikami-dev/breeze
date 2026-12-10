/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « Pochette animée »: cuts a few seconds out of a clip's
/// video file without fetching the rest. The video-only MP4 files YouTube
/// serves are made of a head (`ftyp`, `moov`), an index of their pieces
/// (`sidx`) and the pieces themselves (`moof` + `mdat`, a few seconds
/// each, each starting on a whole picture). The head and two or three
/// pieces, their clock set back to zero, are a small MP4 file of their own
/// that the phone loops from its storage: one small download per song.
/// Pure functions on bytes; anything unexpected gives null.
library;

import 'dart:typed_data';

/// One piece listed by the index.
class LoopSlicePiece {
  const LoopSlicePiece({
    required this.start,
    required this.length,
    required this.offset,
    required this.bytes,
  });

  /// Where the piece plays in the clip.
  final Duration start;
  final Duration length;

  /// Where the piece is in the file.
  final int offset;
  final int bytes;
}

/// The start of a video file, read.
class LoopSliceHead {
  const LoopSliceHead({this.init, this.pieces = const [], this.needBytes = 0});

  /// The file's head (everything before the index), to put before pieces.
  final Uint8List? init;
  final List<LoopSlicePiece> pieces;

  /// Not null and not zero: the index goes on past what was given; this
  /// many bytes of the file's start are needed.
  final int needBytes;

  bool get complete => init != null && pieces.isNotEmpty;
}

/// The most pieces an index may list (a 3 hour video in 5 s pieces).
const _mostPieces = 4000;

int _u32(ByteData data, int at) => data.getUint32(at);

String _type(Uint8List bytes, int at) =>
    String.fromCharCodes(bytes, at + 4, at + 8);

/// The size of the box at [at] and its header's length, or null when the
/// box is malformed or its header is cut.
({int size, int header})? _box(Uint8List bytes, ByteData data, int at) {
  if (at + 8 > bytes.length) return null;
  var size = _u32(data, at);
  var header = 8;
  if (size == 1) {
    if (at + 16 > bytes.length) return null;
    final high = _u32(data, at + 8);
    if (high != 0) return null; // Over 4 GB: not a clip.
    size = _u32(data, at + 12);
    header = 16;
  }
  if (size < header) return null;
  return (size: size, header: header);
}

/// Reads the start of a video file ([bytes], from its first byte): its
/// head and the index of its pieces. Null when it is not such a file (no
/// `ftyp` and `moov` first, pieces before any index, a broken index).
LoopSliceHead? readLoopSliceHead(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var at = 0;
  var sawFtyp = false;
  var sawMoov = false;
  while (true) {
    final box = _box(bytes, data, at);
    if (box == null) {
      // The next header is cut: more of the file is needed, within reason.
      if (at + 16 > bytes.length && bytes.length < (1 << 20) && at > 0) {
        return LoopSliceHead(needBytes: at + 4096);
      }
      return null;
    }
    final type = _type(bytes, at);
    if (type == 'moof' || type == 'mdat') return null; // No index.
    if (type == 'sidx') {
      if (!sawFtyp || !sawMoov) return null;
      final end = at + box.size;
      if (end > bytes.length) {
        return end > (1 << 20) ? null : LoopSliceHead(needBytes: end);
      }
      final pieces = _readIndex(data, at + box.header, end, end);
      if (pieces == null || pieces.isEmpty) return null;
      return LoopSliceHead(
        init: Uint8List.sublistView(bytes, 0, at),
        pieces: pieces,
      );
    }
    if (type == 'ftyp') sawFtyp = true;
    if (type == 'moov') sawMoov = true;
    at += box.size;
    if (at > (1 << 20)) return null;
  }
}

/// The pieces of a `sidx` box whose content is [from]..[end]; offsets are
/// counted from [anchor] (the first byte after the box).
List<LoopSlicePiece>? _readIndex(ByteData data, int from, int end, int anchor) {
  var at = from;
  if (at + 12 > end) return null;
  final version = data.getUint8(at);
  at += 4; // version and flags
  at += 4; // reference id
  final timescale = _u32(data, at);
  at += 4;
  if (timescale == 0) return null;
  int earliest, firstOffset;
  if (version == 0) {
    if (at + 8 > end) return null;
    earliest = _u32(data, at);
    firstOffset = _u32(data, at + 4);
    at += 8;
  } else {
    if (at + 16 > end) return null;
    if (_u32(data, at) != 0 || _u32(data, at + 8) != 0) return null;
    earliest = _u32(data, at + 4);
    firstOffset = _u32(data, at + 12);
    at += 16;
  }
  if (at + 4 > end) return null;
  final count = data.getUint16(at + 2);
  at += 4;
  if (count == 0 || count > _mostPieces || at + count * 12 > end) return null;

  final pieces = <LoopSlicePiece>[];
  var offset = anchor + firstOffset;
  var time = earliest;
  for (var i = 0; i < count; i++) {
    final reference = _u32(data, at);
    final duration = _u32(data, at + 4);
    at += 12;
    // An index of indexes: not a file the app knows how to cut.
    if (reference & 0x80000000 != 0) return null;
    final size = reference & 0x7FFFFFFF;
    if (size == 0) return null;
    pieces.add(
      LoopSlicePiece(
        start: Duration(microseconds: time * 1000000 ~/ timescale),
        length: Duration(microseconds: duration * 1000000 ~/ timescale),
        offset: offset,
        bytes: size,
      ),
    );
    offset += size;
    time += duration;
  }
  return pieces;
}

/// A small MP4 file made of [init] (see [LoopSliceHead.init]) and
/// [pieces], the bytes of consecutive pieces. The pieces' clock is set
/// back so the first one starts at zero (they would otherwise play at
/// their time in the whole clip, after a long still picture). Null when
/// [pieces] is not a run of whole `moof` + `mdat` boxes.
Uint8List? buildLoopSlice(Uint8List init, Uint8List pieces) {
  final out = Uint8List(init.length + pieces.length)
    ..setRange(0, init.length, init)
    ..setRange(init.length, init.length + pieces.length, pieces);
  final data = ByteData.sublistView(out);
  var at = init.length;
  int? base;
  var fragments = 0;
  while (at < out.length) {
    final box = _box(out, data, at);
    if (box == null || at + box.size > out.length) return null;
    if (_type(out, at) == 'moof') {
      fragments++;
      final rebased = _rebase(out, data, at + box.header, at + box.size, base);
      if (rebased == null) return null;
      base = rebased;
    }
    at += box.size;
  }
  return fragments == 0 ? null : out;
}

/// Sets back the decode times (`tfdt`) of the fragment whose `moof`
/// content is [from]..[end] by [base], or by its own time when [base] is
/// null. Gives the base used, null when the fragment has no readable time.
int? _rebase(Uint8List bytes, ByteData data, int from, int end, int? base) {
  var used = base;
  var found = false;
  var at = from;
  while (at < end) {
    final box = _box(bytes, data, at);
    if (box == null || at + box.size > end) return null;
    if (_type(bytes, at) == 'traf') {
      var inner = at + box.header;
      final trafEnd = at + box.size;
      while (inner < trafEnd) {
        final child = _box(bytes, data, inner);
        if (child == null || inner + child.size > trafEnd) return null;
        if (_type(bytes, inner) == 'tfdt') {
          final content = inner + child.header;
          if (content + 8 > trafEnd) return null;
          final version = data.getUint8(content);
          if (version == 0) {
            final time = _u32(data, content + 4);
            used ??= time;
            if (time < used) return null;
            data.setUint32(content + 4, time - used);
          } else {
            if (content + 12 > trafEnd) return null;
            final time = data.getUint64(content + 4);
            used ??= time;
            if (time < used) return null;
            data.setUint64(content + 4, time - used);
          }
          found = true;
        }
        inner += child.size;
      }
    }
    at += box.size;
  }
  return found ? used : null;
}
