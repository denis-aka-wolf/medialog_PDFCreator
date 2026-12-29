import 'dart:convert';
import 'dart:io';
import 'package:medialog_pdf_creator/src/formats/hed_c001_header.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c013_font_resource.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c019_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c040_state_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c041_expression_reference.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c042_text_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c05c_resource_block.dart';
import 'package:medialog_pdf_creator/src/formats/hed_expression_catalog.dart';
import 'package:medialog_pdf_creator/src/formats/hed_expression_definitions.dart';
import 'package:medialog_pdf_creator/src/formats/hed_graphic_resources.dart';
import 'package:medialog_pdf_creator/src/formats/hed_nested_stream.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_text_flow_analyzer.dart';

/// Exports a lossless, recursively structured HED trace for reverse engineering.
///
/// This tool deliberately does not convert unknown WORD values into layout
/// coordinates. Raw payload bytes can be included with --include-payload.
Future<void> main(List<String> arguments) async {
  final options = _Options.parse(arguments);
  if (options == null) {
    stderr.writeln(
      'Usage: dart run bin/export_hed_trace.dart --input <file.HED> '
      '[--output <trace.json>] [--include-payload]',
    );
    exitCode = 64;
    return;
  }

  try {
    final input = File(options.input);
    if (!await input.exists()) {
      throw FileSystemException('Input HED file does not exist', options.input);
    }
    final bytes = await input.readAsBytes();
    final root = HedReader(bytes, sourceName: input.path).read();
    final streams = <Map<String, Object?>>[];
    var totalRecords = 0;
    var totalBytes = 0;

    void visit(HedStream stream, {String? parent, int depth = 0}) {
      if (depth > 32 || streams.length >= 256) {
        throw const FormatException('Nested HED stream safety limit exceeded.');
      }
      final streamIndex = streams.length;
      final records = <Map<String, Object?>>[];
      final textFlow = const HedTextFlowAnalyzer().analyze(stream);
      final flowByOffset = {
        for (final fragment in textFlow.fragments)
          fragment.sourceOffset: fragment,
      };
      final expressionDefinitions =
          HedExpressionDefinitionCatalog.fromStream(stream);
      final expressionCatalog = HedExpressionCatalog.fromStream(stream);
      final graphics = const HedGraphicResourceReader().read(stream);

      for (final entry in stream.entries) {
        if (entry is HedZeroRegion) {
          records.add({
            'kind': 'zero-region',
            'offset': entry.offset,
            'length': entry.length,
            if (options.includePayload) 'bytesBase64': base64Encode(entry.bytes),
          });
          continue;
        }
        if (entry is! HedRecord) continue;
        final record = entry;
        final item = <String, Object?>{
          'kind': 'record',
          'id': _hex(record.id),
          'offset': record.offset,
          'payloadOffset': record.payloadOffset,
          'payloadLength': record.payload.length,
          'endOffset': record.endOffset,
          'nextOffset': record.nextOffset,
          if (record.externalData != null) ...{
            'externalDataOffset': record.externalDataOffset,
            'externalDataLength': record.externalData!.length,
          },
          if (options.includePayload) ...{
            'payloadBase64': base64Encode(record.payload),
            if (record.externalData != null)
              'externalDataBase64': base64Encode(record.externalData!),
          },
        };

        switch (record.id) {
          case HedC001Header.recordId:
            final value = HedC001Header.fromRecord(record, sourceName: stream.sourceName);
            item['decoded'] = {
              'leadingDword': value.leadingDword,
              'rawPayloadHex': _hexBytes(value.rawPayload),
            };
            break;
          case HedC013FontResource.recordId:
            final value = HedC013FontResource.fromRecord(record, sourceName: stream.sourceName);
            item['decoded'] = {
              'index': value.index,
              'parameters': value.parameters,
              'markerByte': value.marker,
              'resourceBlockHex': _hexBytes(value.resourceBlock),
              'printableAsciiRuns': value.printableAsciiRuns,
            };
            break;
          case HedC019Record.recordId:
            final value = HedC019Record.fromRecord(record, sourceName: stream.sourceName);
            item['decoded'] = {
              'variantTag': _hex(value.variantTag),
              'words': value.words,
              'matchesObservedLayout': value.matchesObservedLayout,
            };
            break;
          case HedC040StateRecord.recordId:
            final value = HedC040StateRecord.fromRecord(record, sourceName: stream.sourceName);
            item['decoded'] = {'words': value.words};
            break;
          case 0xC03E:
            final value = HedExpressionDefinition.fromRecord(
              record,
              sourceName: stream.sourceName,
            );
            item['decoded'] = {
              'expressionIndex': value.index,
              'numericFields': value.numericFields,
              'trailingByte': value.trailingByte,
              'rawPayloadHex': _hexBytes(value.rawPayload),
            };
            break;
          case HedC041ExpressionReference.recordId:
            final value = HedC041ExpressionReference.fromRecord(record, sourceName: stream.sourceName);
            item['decoded'] = {
              'expressionIndex': value.index,
              'numericParameters': value.numericParameters,
              'markerByte': value.markerByte,
              'trailingBytesHex': _hexBytes(value.trailingBytes),
              'definitionMatches': expressionDefinitions.definitionsFor(value.index).length,
              'expressionCandidates': expressionCatalog.entries
                  .where((entry) => entry.index == value.index)
                  .map((entry) => entry.expression)
                  .toList(),
            };
            break;
          case HedC042TextRecord.recordId:
            final value = HedC042TextRecord.fromRecord(record, sourceName: stream.sourceName);
            final fragment = flowByOffset[record.offset];
            item['decoded'] = {
              'rawCode': value.rawCode,
              'handlerAdjustedCode': value.handlerAdjustedCode,
              'textBytesLength': value.textBytes.length,
              'textBytesHex': _hexBytes(value.textBytes),
              'precedingContext': {
                if (fragment?.nearestPrecedingC040 != null)
                  'c040Words': fragment!.nearestPrecedingC040!.words,
                if (fragment?.nearestPrecedingC041 != null)
                  'c041Index': fragment!.nearestPrecedingC041!.index,
                if (fragment?.nearestPrecedingC019 != null)
                  'c019Words': fragment!.nearestPrecedingC019!.words,
                'recordIdsSincePreviousC042':
                    fragment?.interveningRecordIds.map(_hex).toList() ?? const [],
                'zeroRegionLengthsSincePreviousC042':
                    fragment?.interveningZeroRegionLengths ?? const [],
                'association': 'nearest-preceding context only; not proven ownership',
              },
            };
            break;
          case 0xC05B:
            if (record.externalData != null) {
              try {
                final references = const HedExternalTextReader().read(
                  record,
                  expressionCatalog,
                  sourceName: stream.sourceName,
                );
                item['decoded'] = {
                  'referenceCount': references.length,
                  'references': references.map((reference) => {
                    'expression': reference.expression,
                    'externalBlockOffset': reference.offset,
                    'catalogIndices': reference.catalogIndices,
                  }).toList(),
                };
              } on Object catch (error) {
                item['decodeDiagnostic'] = error.toString();
              }
            }
            break;
          case HedC05CResourceBlock.recordId:
            if (record.externalData != null) {
              try {
                final value = HedC05CResourceBlock.fromRecord(record, sourceName: stream.sourceName);
                item['decoded'] = {
                  'entryCount': value.entries.length,
                  'entries': value.entries.map((entry) => {
                    'index': entry.index,
                    'numericParameters': entry.numericParameters,
                    'markerByte': entry.markerByte,
                    'resourceDataHex': _hexBytes(entry.resourceData),
                  }).toList(),
                  'opaqueTailLength': value.opaqueTail.length,
                };
              } on Object catch (error) {
                item['decodeDiagnostic'] = error.toString();
              }
            }
            break;
        }
        records.add(item);
      }

      final graphicItems = graphics.map((resource) => {
        'recordId': _hex(resource.recordId),
        'firstOffset': resource.firstOffset,
        'chunkCount': resource.chunkCount,
        'assembledLength': resource.payload.length,
        'width': resource.width,
        'height': resource.height,
        'format': resource.format,
        'hasPreview': resource.hasPreview,
        if (resource.decodeError != null) 'decodeError': resource.decodeError,
        if (options.includePayload) 'assembledPayloadBase64': base64Encode(resource.payload),
        if (options.includePayload && resource.pngBytes != null)
          'previewPngBase64': base64Encode(resource.pngBytes!),
      }).toList();

      streams.add({
        'streamIndex': streamIndex,
        'sourceName': stream.sourceName,
        'parentWrapper': parent,
        'depth': depth,
        'byteLength': stream.length,
        'recordCount': stream.records.length,
        'records': records,
        'graphics': graphicItems,
        'textFlowFragmentCount': textFlow.fragments.length,
        'unresolvedC041Indices': expressionDefinitions.unresolvedActiveIndices.toList()..sort(),
        'unreferencedC03EIndices': expressionDefinitions.unreferencedDefinitions
            .map((item) => item.index).toSet().toList()..sort(),
      });
      totalRecords += stream.records.length;
      totalBytes += stream.length;

      for (final wrapper in stream.records.where(
        (record) => record.id == 0xC04B || record.id == 0xC04D,
      )) {
        final nested = const HedNestedStreamReader().read(
          wrapper,
          sourceName: stream.sourceName,
        );
        visit(
          nested.stream,
          parent: '${_hex(wrapper.id)} @ ${wrapper.offset}',
          depth: depth + 1,
        );
      }
    }

    visit(root);
    final document = <String, Object?>{
      'format': 'MyMed HED forensic trace',
      'schemaVersion': 1,
      'source': input.absolute.path,
      'sourceLength': bytes.length,
      'includePayload': options.includePayload,
      'streamCount': streams.length,
      'totalRecordCount': totalRecords,
      'totalStreamBytes': totalBytes,
      'interpretationPolicy': [
        'Offsets and lengths refer to the original HED byte stream for each stream.',
        'C040/C041/C019 associations are proximity context, not proven visual ownership.',
        'C042 raw and handler-adjusted codes are both preserved.',
        'Unknown record payloads remain opaque; use --include-payload for byte-complete export.',
        'No coordinate, font size, page size, or paragraph meaning is inferred from unknown fields.',
      ],
      'streams': streams,
    };
    final json = const JsonEncoder.withIndent('  ').convert(document);
    if (options.output == null) {
      stdout.writeln(json);
    } else {
      final output = File(options.output!);
      await output.parent.create(recursive: true);
      await output.writeAsString(json, flush: true);
      stderr.writeln('HED trace written: ${output.absolute.path}');
      stderr.writeln('Streams: ${streams.length}; records: $totalRecords; bytes: $totalBytes');
    }
  } on Object catch (error, stackTrace) {
    stderr.writeln('HED trace export failed: $error');
    stderr.writeln(stackTrace);
    exitCode = 65;
  }
}

String _hex(int value) =>
    '0x${value.toRadixString(16).padLeft(4, '0').toUpperCase()}';

String _hexBytes(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase()).join();

class _Options {
  const _Options({
    required this.input,
    required this.output,
    required this.includePayload,
  });

  final String input;
  final String? output;
  final bool includePayload;

  static _Options? parse(List<String> arguments) {
    String? input;
    String? output;
    var includePayload = false;
    for (var index = 0; index < arguments.length; index++) {
      final argument = arguments[index];
      if (argument == '--include-payload') {
        includePayload = true;
      } else if (argument == '--input' || argument == '-i') {
        if (index + 1 >= arguments.length) return null;
        input = arguments[++index];
      } else if (argument.startsWith('--input=')) {
        input = argument.substring(8);
      } else if (argument == '--output' || argument == '-o') {
        if (index + 1 >= arguments.length) return null;
        output = arguments[++index];
      } else if (argument.startsWith('--output=')) {
        output = argument.substring(9);
      } else {
        return null;
      }
    }
    if (input == null || input.trim().isEmpty) return null;
    return _Options(input: input, output: output, includePayload: includePayload);
  }
}
