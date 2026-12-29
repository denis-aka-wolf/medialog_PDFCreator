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

  /// Hexadecimal view of the five observed WORD parameters, in stream order.
  /// Values are exposed without assigning them undocumented meanings.
  List<String> get numericParametersHex => List.unmodifiable(
        numericParameters.map(
          (value) => '0x${value.toRadixString(16).padLeft(4, '0').toUpperCase()}',
        ),
      );

  /// Hexadecimal view of the observed marker byte.
  String get markerByteHex =>
      '0x${markerByte.toRadixString(16).padLeft(2, '0').toUpperCase()}';

  /// Hexadecimal view of bytes following the 13-byte observed preamble.
  String get trailingBytesHex => trailingBytes
      .map((value) => value.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');

  factory HedC041ExpressionReference.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C041 expression reference, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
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
