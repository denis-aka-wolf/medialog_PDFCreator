import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Structural view of C001. Its first DWORD is retained as an observed
/// leading value; its meaning is not assumed to be a universal text count.
class HedC001Header {
  HedC001Header._({required this.leadingDword, required this.rawPayload});

  static const recordId = 0xC001;

  final int leadingDword;
  final Uint8List rawPayload;

  factory HedC001Header.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C001 record, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.length < 4) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.payloadOffset,
        message: 'C001 payload must contain its observed four-byte leading value',
      );
    }
    final data = record.payload;
    final value = data[0] |
        (data[1] << 8) |
        (data[2] << 16) |
        (data[3] << 24);
    return HedC001Header._(
      leadingDword: value,
      rawPayload: Uint8List.fromList(data),
    );
  }
}
