import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Полезная нагрузка C019, разобранная только по подтверждённым границам WORD.
///
/// Первый WORD сохраняется как маркер варианта. Его смысл и назначение
/// остальных WORD пока не установлены.
class HedC019Record {
  HedC019Record._({
    required this.variantTag,
    required this.words,
    required this.rawPayload,
  });

  static const recordId = 0xC019;

  /// Наблюдавшиеся пары «маркер/количество WORD» в нескольких HED-образцах.
  /// Таблица описывает образцы, а не доказывает семантику маркеров.
  static const Map<int, int> observedWordCounts = {
    1: 6,
    3: 16,
    4: 21,
    0x3F03: 16,
    0x3F05: 26,
  };

  final int variantTag;

  /// Все WORD, включая [variantTag], в исходном порядке.
  final List<int> words;

  final Uint8List rawPayload;

  /// Возвращает true только для пары маркер/количество, встречавшейся в образцах.
  bool get matchesObservedLayout =>
      observedWordCounts[variantTag] == words.length;

  factory HedC019Record.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C019 record, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.length < 2 || record.payload.length.isOdd) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'C019 payload must contain one or more complete WORD values',
      );
    }

    final words = <int>[];
    for (var offset = 0; offset < record.payload.length; offset += 2) {
      words.add(record.payload[offset] | (record.payload[offset + 1] << 8));
    }

    return HedC019Record._(
      variantTag: words.first,
      words: List.unmodifiable(words),
      rawPayload: Uint8List.fromList(record.payload),
    );
  }
}
