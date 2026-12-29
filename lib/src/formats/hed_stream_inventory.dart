import '../binary/binary_format_exception.dart';
import 'hed_c019_record.dart';
import 'hed_c040_state_record.dart';
import 'hed_c041_expression_reference.dart';
import 'hed_c042_text_record.dart';
import 'hed_expression_catalog.dart';
import 'hed_expression_definitions.dart';
import 'hed_graphic_resources.dart';
import 'hed_nested_stream.dart';
import 'hed_reader.dart';

/// Immutable, recursive structural inventory of an HED document.
///
/// This is deliberately an inspection model, not a visual interpretation.
/// Unknown record payloads remain untouched in [HedStream] and are represented
/// here by counts and source offsets only.
class HedStreamInventory {
  const HedStreamInventory._({required this.streams});

  static const maxNestedDepth = 32;
  static const maxStreamCount = 256;

  factory HedStreamInventory.fromStream(HedStream root) {
    final result = <HedStreamInventoryEntry>[];

    void visit(
      HedStream stream, {
      String? parentWrapper,
      int depth = 0,
    }) {
      if (depth > maxNestedDepth) {
        throw const FormatException(
          'HED nested-stream depth exceeds the safe inventory limit.',
        );
      }
      if (result.length >= maxStreamCount) {
        throw const FormatException(
          'HED nested-stream count exceeds the safe inventory limit.',
        );
      }
      final records = stream.records.toList(growable: false);
      final counts = <int, int>{};
      for (final record in records) {
        counts.update(record.id, (value) => value + 1, ifAbsent: () => 1);
      }

      final definitions = HedExpressionDefinitionCatalog.fromStream(stream);
      final expressionCatalog = HedExpressionCatalog.fromStream(stream);
      final references = records
          .where((record) => record.id == HedC041ExpressionReference.recordId)
          .map((record) => HedC041ExpressionReference.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);
      final states = records
          .where((record) => record.id == HedC040StateRecord.recordId)
          .map((record) => HedC040StateRecord.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);
      final paragraphs = records
          .where((record) => record.id == HedC019Record.recordId)
          .map((record) => HedC019Record.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);
      final textRecords = records
          .where((record) => record.id == HedC042TextRecord.recordId)
          .map((record) => HedC042TextRecord.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);
      final externalReferences = <HedExternalTextReference>[];
      final externalTextDiagnostics = <String>[];
      for (final record in records.where(
        (item) => item.id == 0xC05B && item.externalData != null,
      )) {
        try {
          externalReferences.addAll(
            const HedExternalTextReader().read(
              record,
              expressionCatalog,
              sourceName: stream.sourceName,
            ),
          );
        } on BinaryFormatException catch (error) {
          externalTextDiagnostics.add(
            'C05B @ 0x${record.offset.toRadixString(16)}: $error',
          );
        }
      }

      result.add(HedStreamInventoryEntry(
        sourceName: stream.sourceName,
        parentWrapper: parentWrapper,
        byteLength: stream.length,
        recordCount: records.length,
        recordCounts: Map.unmodifiable(counts),
        zeroRegionLengths: List.unmodifiable(
          stream.zeroRegions.map((region) => region.length),
        ),
        c019Records: List.unmodifiable(paragraphs),
        c040Records: List.unmodifiable(states),
        c041References: List.unmodifiable(references),
        c042Records: List.unmodifiable(textRecords),
        c03eDefinitionCount: definitions.definitions.length,
        c03fExpressionCount: expressionCatalog.entries.length,
        unresolvedC041Indices: List.unmodifiable(
          definitions.unresolvedActiveIndices.toList()..sort(),
        ),
        unreferencedC03eIndices: List.unmodifiable(
          definitions.unreferencedDefinitions.map((item) => item.index).toSet().toList()..sort(),
        ),
        externalTextReferences: List.unmodifiable(externalReferences),
        externalTextDiagnostics: List.unmodifiable(externalTextDiagnostics),
        graphicResources: List.unmodifiable(
          const HedGraphicResourceReader().read(stream),
        ),
      ));

      for (final wrapper in records.where(
        (record) => record.id == 0xC04B || record.id == 0xC04D,
      )) {
        final nested = const HedNestedStreamReader().read(
          wrapper,
          sourceName: stream.sourceName,
        );
        visit(
          nested.stream,
          parentWrapper:
              '0x${wrapper.id.toRadixString(16).toUpperCase()} @ 0x${wrapper.offset.toRadixString(16)}',
          depth: depth + 1,
        );
      }
    }

    visit(root);
    return HedStreamInventory._(streams: List.unmodifiable(result));
  }

  final List<HedStreamInventoryEntry> streams;

  int get totalRecordCount =>
      streams.fold(0, (sum, stream) => sum + stream.recordCount);

  int get totalGraphicResourceCount => streams.fold(
        0,
        (sum, stream) => sum + stream.graphicResources.length,
      );
}

class HedStreamInventoryEntry {
  const HedStreamInventoryEntry({
    required this.sourceName,
    required this.parentWrapper,
    required this.byteLength,
    required this.recordCount,
    required this.recordCounts,
    required this.zeroRegionLengths,
    required this.c019Records,
    required this.c040Records,
    required this.c041References,
    required this.c042Records,
    required this.c03eDefinitionCount,
    required this.c03fExpressionCount,
    required this.unresolvedC041Indices,
    required this.unreferencedC03eIndices,
    required this.externalTextReferences,
    required this.externalTextDiagnostics,
    required this.graphicResources,
  });

  final String sourceName;
  final String? parentWrapper;
  final int byteLength;
  final int recordCount;
  final Map<int, int> recordCounts;
  final List<int> zeroRegionLengths;
  final List<HedC019Record> c019Records;
  final List<HedC040StateRecord> c040Records;
  final List<HedC041ExpressionReference> c041References;
  final List<HedC042TextRecord> c042Records;
  final int c03eDefinitionCount;
  final int c03fExpressionCount;
  final List<int> unresolvedC041Indices;
  final List<int> unreferencedC03eIndices;
  final List<HedExternalTextReference> externalTextReferences;
  final List<String> externalTextDiagnostics;
  final List<HedGraphicResource> graphicResources;
}
