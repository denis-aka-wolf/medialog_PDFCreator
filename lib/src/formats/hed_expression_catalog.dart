import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// One indexed expression stored in a C03F record.
class HedExpressionCatalogEntry {
  const HedExpressionCatalogEntry({
    required this.index,
    required this.expressionBytes,
  });

  final int index;
  final Uint8List expressionBytes;

  /// Expression syntax observed in C03F is byte-oriented and ASCII-compatible.
  String get expression => String.fromCharCodes(expressionBytes);
}

/// Index of the expressions declared by C03F records in one HED stream.
class HedExpressionCatalog {
  HedExpressionCatalog._(this.entries, this._indicesByExpression);

  factory HedExpressionCatalog.fromStream(HedStream stream) {
    final entries = <HedExpressionCatalogEntry>[];
    final indices = <String, List<int>>{};

    for (final record in stream.records.where((item) => item.id == 0xC03F)) {
      if (record.payload.length < 3) {
        throw BinaryFormatException(
          sourceName: stream.sourceName,
          offset: record.offset,
          message: 'C03F expression record is shorter than index plus terminator',
        );
      }

      if (record.payload.last != 0) {
        throw BinaryFormatException(
          sourceName: stream.sourceName,
          offset: record.offset,
          message: 'C03F expression is missing its observed NUL terminator',
        );
      }

      final index = record.payload[0] | (record.payload[1] << 8);
      final expressionBytes = Uint8List.fromList(
        record.payload.sublist(2, record.payload.length - 1),
      );
      final entry = HedExpressionCatalogEntry(
        index: index,
        expressionBytes: expressionBytes,
      );
      entries.add(entry);
      indices.putIfAbsent(entry.expression, () => <int>[]).add(index);
    }

    return HedExpressionCatalog._(
      List.unmodifiable(entries),
      {
        for (final entry in indices.entries)
          entry.key: List<int>.unmodifiable(entry.value),
      },
    );
  }

  final List<HedExpressionCatalogEntry> entries;
  final Map<String, List<int>> _indicesByExpression;

  /// Returns every index for an expression. Duplicate expressions at
  /// different indices are preserved rather than silently collapsed.
  List<int> indicesFor(String expression) =>
      _indicesByExpression[expression] ?? const <int>[];
}

/// A reference marker found in the external text block of a C05B record.
class HedExternalTextReference {
  const HedExternalTextReference({
    required this.expression,
    required this.offset,
    required this.catalogIndices,
  });

  /// Exact ASCII-compatible marker, for example {{R}[TQ]PMT_QUERY9.INN}.
  final String expression;

  /// Byte offset relative to the beginning of the C05B external block.
  final int offset;

  /// All matching C03F indices. An empty list means no exact catalog match.
  final List<int> catalogIndices;
}

/// Extracts explicit {{R}[...]} references from a C05B external text block.
///
/// This reader does not decode the surrounding text, evaluate formulas, or
/// infer the meaning of resource fields. It scans only the ASCII marker
/// syntax and matches complete markers against the C03F expression catalog.
class HedExternalTextReader {
  const HedExternalTextReader();

  static const _marker = <int>[123, 123, 82, 125, 91]; // {{R}[

  List<HedExternalTextReference> read(
    HedRecord record,
    HedExpressionCatalog catalog, {
    String sourceName = '<memory>',
  }) {
    if (record.id != 0xC05B) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C05B text resource, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }

    final bytes = record.externalData;
    if (bytes == null) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'C05B record has no external data block',
      );
    }

    final references = <HedExternalTextReference>[];
    var offset = 0;
    while (offset <= bytes.length - _marker.length) {
      if (!_matches(bytes, offset, _marker)) {
        offset++;
        continue;
      }

      final start = offset;
      var end = start + _marker.length;
      while (end < bytes.length && bytes[end] != 125) {
        end++;
      }
      if (end == bytes.length) {
        throw BinaryFormatException(
          sourceName: sourceName,
          offset: (record.externalDataOffset ?? record.endOffset) + start,
          message: 'C05B reference marker has no closing brace',
        );
      }

      final expression = String.fromCharCodes(bytes.sublist(start, end + 1));
      references.add(HedExternalTextReference(
        expression: expression,
        offset: start,
        catalogIndices: List<int>.unmodifiable(catalog.indicesFor(expression)),
      ));
      offset = end + 1;
    }

    return List.unmodifiable(references);
  }

  bool _matches(Uint8List bytes, int offset, List<int> pattern) {
    for (var index = 0; index < pattern.length; index++) {
      if (bytes[offset + index] != pattern[index]) return false;
    }
    return true;
  }
}
