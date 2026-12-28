import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// A C019 payload parsed only at the verified WORD boundary.
///
/// The first WORD is retained as a variant tag. Its semantic meaning and the
/// meanings of the remaining WORDs are not yet established.
class HedC019Record {
  HedC019Record._({
    required this.variantTag,
    required this.words,
    required this.rawPayload,
  });

  static const recordId = 0xC019;

  /// Observed pairs: tag 1 / 6 WORDs, tag 3 / 16 WORDs,
  /// tag 4 / 21 WORDs. This table describes samples, not proven semantics.
  static const Map<int, int> observedWordCounts = {
    1: 6,
    3: 16,
    4: 21,
    0x3F03: 16,
    0x3F05: 26,
  };

  final int variantTag;

  /// All WORDs, including [variantTag], in original order.
  final List<int> words;

  final Uint8List rawPayload;

  /// True only for a tag/count pair seen in the examined HED samples.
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
