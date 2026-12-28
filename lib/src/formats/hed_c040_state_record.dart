import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Наблюдаемая 20-байтовая запись C040.
///
/// Payload состоит из десяти WORD. H5KRNL32 переносит часть значений в
/// состояние объекта документа, но полное соответствие WORD и полям объекта
/// ещё не восстановлено. Поэтому все десять значений остаются безымянными.
class HedC040StateRecord {
  HedC040StateRecord._({
    required this.words,
    required this.rawPayload,
  });

  static const recordId = 0xC040;
  static const observedPayloadLength = 20;
  static const observedWordCount = 10;

  final List<int> words;
  final Uint8List rawPayload;

  factory HedC040StateRecord.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C040 state record, got 0x\${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.length != observedPayloadLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Observed C040 payload must be 20 bytes, got \${record.payload.length}',
      );
    }

    final words = <int>[];
    for (var offset = 0; offset < record.payload.length; offset += 2) {
      words.add(record.payload[offset] | (record.payload[offset + 1] << 8));
    }

    return HedC040StateRecord._(
      words: List.unmodifiable(words),
      rawPayload: Uint8List.fromList(record.payload),
    );
  }
}
