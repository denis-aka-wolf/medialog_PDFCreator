import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';
import 'hed_c041_expression_reference.dart';

/// Наблюдавшиеся варианты записи определения C03E.
///
/// Подтверждены payload длиной 13, 17 и 21 байт: после WORD-индекса
/// следуют соответственно пять, семь или девять WORD-полей и завершающий
/// BYTE. Числовые поля сохраняются без назначения им семантики; исходный
/// payload доступен целиком.
class HedExpressionDefinition {
  HedExpressionDefinition._({
    required this.index,
    required this.numericFields,
    required this.trailingByte,
    required this.rawPayload,
  });

  static const recordId = 0xC03E;

  final int index;
  final List<int> numericFields;
  final int trailingByte;
  final Uint8List rawPayload;

  factory HedExpressionDefinition.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C03E definition record, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    final payloadLength = record.payload.length;
    if (payloadLength != 13 && payloadLength != 17 && payloadLength != 21) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Unsupported C03E definition payload length $payloadLength; supported observed variants are 13, 17 and 21 bytes',
      );
    }

    final index = record.payload[0] | (record.payload[1] << 8);
    final fields = <int>[];
    for (var offset = 2; offset < payloadLength - 1; offset += 2) {
      fields.add(record.payload[offset] | (record.payload[offset + 1] << 8));
    }

    return HedExpressionDefinition._(
      index: index,
      numericFields: List.unmodifiable(fields),
      trailingByte: record.payload[payloadLength - 1],
      rawPayload: Uint8List.fromList(record.payload),
    );
  }
}

/// Связывает определения C03E со ссылками-индексами C041 в одном потоке.
///
/// C041 рассматривается только как ссылка по индексу. Причина, по которой
/// определение используется или пропускается, пока не установлена.
class HedExpressionDefinitionCatalog {
  HedExpressionDefinitionCatalog._({
    required this.definitions,
    required this.references,
    required this.activeIndices,
  });

  factory HedExpressionDefinitionCatalog.fromStream(HedStream stream) {
    final definitions = stream.records
        .where((record) => record.id == 0xC03E)
        .map((record) => HedExpressionDefinition.fromRecord(
              record,
              sourceName: stream.sourceName,
            ))
        .toList(growable: false);

    final references = stream.records
        .where((record) => record.id == HedC041ExpressionReference.recordId)
        .map((record) => HedC041ExpressionReference.fromRecord(
              record,
              sourceName: stream.sourceName,
            ))
        .toList(growable: false);
    final activeIndices = references.map((reference) => reference.index).toSet();

    return HedExpressionDefinitionCatalog._(
      definitions: List.unmodifiable(definitions),
      references: List.unmodifiable(references),
      activeIndices: Set.unmodifiable(activeIndices),
    );
  }

  final List<HedExpressionDefinition> definitions;
  final List<HedC041ExpressionReference> references;
  final Set<int> activeIndices;

  List<HedExpressionDefinition> definitionsFor(int index) =>
      List.unmodifiable(definitions.where((item) => item.index == index));

  List<HedExpressionDefinition> get unreferencedDefinitions =>
      List.unmodifiable(
        definitions.where((item) => !activeIndices.contains(item.index)),
      );

  Set<int> get unresolvedActiveIndices => Set.unmodifiable(
        activeIndices.where(
          (index) => !definitions.any((item) => item.index == index),
        ),
      );
}
