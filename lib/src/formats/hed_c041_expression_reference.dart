import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Структурная модель ссылки C041 на индекс выражения.
///
/// Наблюдаемый payload: WORD индекса, пять WORD-параметров, BYTE-маркер,
/// затем дополнительные байты. Назначение пяти WORD и BYTE не установлено;
/// дополнительные байты сохраняются без предположений об их кодировке.
class HedC041ExpressionReference {
  HedC041ExpressionReference._({
    required this.index,
    required this.numericParameters,
    required this.markerByte,
    required this.trailingBytes,
    required this.rawPayload,
  });

  static const recordId = 0xC041;
  static const preambleLength = 13;

  final int index;
  final List<int> numericParameters;
  final int markerByte;
  final Uint8List trailingBytes;
  final Uint8List rawPayload;

  factory HedC041ExpressionReference.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C041 expression reference, got 0x\${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.length < preambleLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'C041 payload must contain its 13-byte observed preamble',
      );
    }

    final index = record.payload[0] | (record.payload[1] << 8);
    final parameters = <int>[];
    for (var offset = 2; offset < 12; offset += 2) {
      parameters.add(record.payload[offset] | (record.payload[offset + 1] << 8));
    }

    return HedC041ExpressionReference._(
      index: index,
      numericParameters: List.unmodifiable(parameters),
      markerByte: record.payload[12],
      trailingBytes: Uint8List.fromList(
        record.payload.sublist(preambleLength),
      ),
      rawPayload: Uint8List.fromList(record.payload),
    );
  }
}
