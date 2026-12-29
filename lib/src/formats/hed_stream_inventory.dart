import '../binary/binary_format_exception.dart';
import 'hed_c001_header.dart';
import 'hed_c013_font_resource.dart';
import 'hed_c019_record.dart';
import 'hed_c01c_control_record.dart';
import 'hed_c040_state_record.dart';
import 'hed_c041_expression_reference.dart';
import 'hed_c042_text_record.dart';
import 'hed_c05c_resource_block.dart';
import 'hed_expression_catalog.dart';
import 'hed_expression_definitions.dart';
import 'hed_graphic_resources.dart';
import 'hed_nested_stream.dart';
import 'hed_text_flow_analyzer.dart';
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

      final headers = records
          .where((record) => record.id == HedC001Header.recordId)
          .map((record) => HedC001Header.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);
      final fontResources = records
          .where((record) => record.id == HedC013FontResource.recordId)
          .map((record) => HedC013FontResource.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);
      final boundaries = records
          .where((record) => record.id == HedC01cControlRecord.recordId)
          .map((record) => HedC01cControlRecord.fromRecord(
                record,
                sourceName: stream.sourceName,
              ))
          .toList(growable: false);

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
      final externalDataBlocks = records
          .where((record) => record.externalData != null)
          .map((record) => HedExternalDataBlock(
                recordId: record.id,
                recordOffset: record.offset,
                dataOffset: record.externalDataOffset!,
                length: record.externalData!.length,
              ))
          .toList(growable: false);

      final c05cResourceBlocks = <HedC05CResourceBlock>[];
      final c05cDiagnostics = <String>[];
      for (final record in records.where(
        (item) => item.id == HedC05CResourceBlock.recordId && item.externalData != null,
      )) {
        try {
          c05cResourceBlocks.add(
            HedC05CResourceBlock.fromRecord(
              record,
              sourceName: stream.sourceName,
            ),
          );
        } on BinaryFormatException catch (error) {
          c05cDiagnostics.add(
            'C05C @ 0x${record.offset.toRadixString(16)}: $error',
          );
        }
      }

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
        c001Headers: List.unmodifiable(headers),
        c013FontResources: List.unmodifiable(fontResources),
        c01cControlRecords: List.unmodifiable(boundaries),
        c05cResourceBlocks: List.unmodifiable(c05cResourceBlocks),
        c05cDiagnostics: List.unmodifiable(c05cDiagnostics),
        textFlow: const HedTextFlowAnalyzer().analyze(stream),
        externalDataBlocks: List.unmodifiable(externalDataBlocks),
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
    required this.c001Headers,
    required this.c013FontResources,
    required this.c01cControlRecords,
    required this.c05cResourceBlocks,
    required this.c05cDiagnostics,
    required this.textFlow,
    required this.externalDataBlocks,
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
  final List<HedC001Header> c001Headers;
  final List<HedC013FontResource> c013FontResources;
  final List<HedC01cControlRecord> c01cControlRecords;
  final List<HedC05CResourceBlock> c05cResourceBlocks;
  final List<String> c05cDiagnostics;
  final HedTextFlow textFlow;
  final List<HedExternalDataBlock> externalDataBlocks;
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


/// Location and size of an external byte range consumed by HedReader.
/// The record-specific meaning of the block remains independent of this
/// envelope-level metadata.
class HedExternalDataBlock {
  const HedExternalDataBlock({
    required this.recordId,
    required this.recordOffset,
    required this.dataOffset,
    required this.length,
  });

  final int recordId;
  final int recordOffset;
  final int dataOffset;
  final int length;
}
