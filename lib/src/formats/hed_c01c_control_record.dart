import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// C01C is a zero-payload control record in the inspected HED samples.
/// H5KRNL32 updates internal element/document state while handling it, so it
/// must not be discarded as an empty no-op record.
class HedC01cControlRecord {
  HedC01cControlRecord._({required this.rawPayload});

  static const recordId = 0xC01C;

  final Uint8List rawPayload;

  factory HedC01cControlRecord.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C01C record, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.isNotEmpty) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Observed C01C control record has an empty payload; got ${record.payload.length} byte(s)',
      );
    }
    return HedC01cControlRecord._(rawPayload: Uint8List.fromList(record.payload));
  }
}
