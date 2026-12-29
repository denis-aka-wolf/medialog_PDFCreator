import 'dart:typed_data';

import '../binary/binary_format_exception.dart';

/// One top-level HED record. The payload is kept opaque until its record
/// identifier has a verified decoder.
class HedRecord {
  HedRecord({
    required this.id,
    required this.offset,
    required this.payload,
    this.externalData,
    this.externalDataOffset,
  });

  /// The on-disk 16-bit record identifier, preserved without reinterpretation.
  final int id;

  /// Offset of the four-byte record header in the original stream.
  final int offset;

  /// Exact record payload bytes.
  final Uint8List payload;

  /// Bytes consumed immediately after the record envelope by C05B/C05C/C05E.
  /// Null means that the record does not declare an external data block.
  final Uint8List? externalData;

  /// Absolute offset of [externalData] in the original HED stream.
  final int? externalDataOffset;

  int get payloadOffset => offset + 4;
  int get length => payload.length;

  /// End of the WORD ID + WORD length + payload envelope.
  int get endOffset => payloadOffset + length;

  /// Offset of the next top-level record after any external block.
  int get nextOffset => endOffset + (externalData?.length ?? 0);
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
/// Unknown records are preserved. C05B, C05C and C05E are handled as observed
/// external-block envelopes: a four-byte DWORD length in the record payload,
/// followed by that many bytes outside the record envelope. Consecutive zero
/// bytes at record boundaries are retained as opaque zero regions. External
/// block contents remain uninterpreted.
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

      final recordOffset = offset;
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

      final payload = Uint8List.fromList(data.sublist(payloadOffset, endOffset));
      Uint8List? externalData;
      int? externalDataOffset;

      // Reverse-engineered C05B/C05C/C05E handlers read a DWORD byte count from
      // the four-byte record payload, then consume that many bytes directly
      // from the stream before dispatching the next record.
      if (id == 0xC05B || id == 0xC05C || id == 0xC05E) {
        if (payload.length != 4) {
          throw BinaryFormatException(
            sourceName: sourceName,
            offset: offset,
            message: 'HED record 0x${id.toRadixString(16)} must contain a four-byte external-data length',
          );
        }

        final externalLength = payload[0] |
            (payload[1] << 8) |
            (payload[2] << 16) |
            (payload[3] << 24);
        final dataOffset = endOffset;
        final externalEnd = dataOffset + externalLength;

        if (externalEnd > data.length) {
          throw BinaryFormatException(
            sourceName: sourceName,
            offset: dataOffset,
            message: 'HED record 0x${id.toRadixString(16)} declares $externalLength external byte(s), only ${data.length - dataOffset} remain',
          );
        }

        externalDataOffset = dataOffset;
        externalData = Uint8List.fromList(data.sublist(dataOffset, externalEnd));
        offset = externalEnd;
      } else {
        offset = endOffset;
      }

      entries.add(HedRecord(
        id: id,
        offset: recordOffset,
        payload: payload,
        externalData: externalData,
        externalDataOffset: externalDataOffset,
      ));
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
