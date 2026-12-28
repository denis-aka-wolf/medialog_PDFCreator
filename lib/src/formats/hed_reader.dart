import 'dart:typed_data';

import '../binary/binary_format_exception.dart';

/// One top-level HED record. The payload is kept opaque until its record
/// identifier has a verified decoder.
class HedRecord {
  HedRecord({
    required this.id,
    required this.offset,
    required this.payload,
  });

  /// The on-disk 16-bit record identifier, preserved without reinterpretation.
  final int id;

  /// Offset of the four-byte record header in the original stream.
  final int offset;

  /// Exact record payload bytes.
  final Uint8List payload;

  int get payloadOffset => offset + 4;
  int get length => payload.length;
  int get endOffset => payloadOffset + length;
}

/// A consecutive zero-filled region found at a record boundary.
///
/// Its meaning is not known. It is deliberately not called padding or
/// alignment, and its original bytes and offset are retained.
class HedZeroRegion {
  HedZeroRegion({
    required this.offset,
    required this.bytes,
  });

  final int offset;
  final Uint8List bytes;

  int get length => bytes.length;
}

/// A structurally scanned HED stream. This is not yet a semantic document.
class HedStream {
  const HedStream({
    required this.sourceName,
    required this.length,
    required this.entries,
  });

  final String sourceName;
  final int length;
  final List<Object> entries;

  Iterable<HedRecord> get records => entries.whereType<HedRecord>();
  Iterable<HedZeroRegion> get zeroRegions =>
      entries.whereType<HedZeroRegion>();
}

/// Reads the observed HED top-level record envelope:
/// WORD record ID, WORD payload length, payload bytes.
///
/// Unknown records are preserved. Consecutive zero bytes encountered at a
/// record boundary are retained as opaque zero regions. No record-specific
/// meaning, encoding, or rendering behavior is inferred here.
class HedReader {
  const HedReader(this.bytes, {this.sourceName = '<memory>'});

  final List<int> bytes;
  final String sourceName;

  HedStream read() {
    final data = Uint8List.fromList(bytes);
    final entries = <Object>[];
    var offset = 0;

    while (offset < data.length) {
      final remaining = data.length - offset;

      if (_isZeroRegionStart(data, offset, remaining)) {
        final start = offset;
        while (offset < data.length && data[offset] == 0) {
          offset++;
        }
        entries.add(HedZeroRegion(
          offset: start,
          bytes: Uint8List.fromList(data.sublist(start, offset)),
        ));
        continue;
      }

      if (remaining < 4) {
        throw BinaryFormatException(
          sourceName: sourceName,
          offset: offset,
          message: 'Incomplete HED record header: need 4 bytes, only $remaining remain',
        );
      }

      final id = data[offset] | (data[offset + 1] << 8);
      final length = data[offset + 2] | (data[offset + 3] << 8);
      final payloadOffset = offset + 4;
      final endOffset = payloadOffset + length;

      if (endOffset > data.length) {
        final idText = id.toRadixString(16).padLeft(4, '0');
        throw BinaryFormatException(
          sourceName: sourceName,
          offset: offset,
          message: 'HED record 0x$idText declares $length payload byte(s), only ${data.length - payloadOffset} remain',
        );
      }

      entries.add(HedRecord(
        id: id,
        offset: offset,
        payload: Uint8List.fromList(data.sublist(payloadOffset, endOffset)),
      ));
      offset = endOffset;
    }

    return HedStream(
      sourceName: sourceName,
      length: data.length,
      entries: List.unmodifiable(entries),
    );
  }

  bool _isZeroRegionStart(Uint8List data, int offset, int remaining) {
    if (data[offset] != 0) return false;
    if (remaining < 4) {
      return data.sublist(offset).every((byte) => byte == 0);
    }
    return data[offset + 1] == 0 &&
        data[offset + 2] == 0 &&
        data[offset + 3] == 0;
  }
}
