import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:medialog_pdf_creator/src/formats/client_dataset_dat_probe.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request_envelope.dart';
import 'package:medialog_pdf_creator/src/formats/tpf0_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c019_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c040_state_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c041_expression_reference.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c042_text_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_state_snapshot_analyzer.dart';
import 'package:medialog_pdf_creator/src/data/template_render_service.dart';
import 'package:medialog_pdf_creator/src/core/document_source.dart';

final _log = Logger('medialog_pdf_creator');

Future<void> main(List<String> arguments) async {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((record) {
    stderr.writeln('[${record.level.name}] ${record.message}');
  });

  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addCommand(
      'inspect',
      ArgParser()
        ..addOption('input', abbr: 'i', help: 'REQ or R<ID> file to inspect.')
        ..addFlag('typed', defaultsTo: false,
            help: 'Include the typed TDBRequest view.'),
    )
    ..addCommand(
      'inspect-hed-state',
      ArgParser()
        ..addOption('input', abbr: 'i', help: 'HED file to inspect.'),
    )
    ..addCommand(
      'inspect-dat',
      ArgParser()
        ..addOption('input', abbr: 'i', help: 'DAT file to probe.')
        ..addOption('min-string-length', defaultsTo: '3',
            help: 'Minimum printable ASCII run length.'),
    )
    ..addCommand(
      'render',
      ArgParser()
        ..addOption('source-type', defaultsTo: 'TEMPLATE')
        ..addOption('source-id')
        ..addOption('output', abbr: 'o')
        ..addOption('config-dir', help: 'Directory containing AUTOMEDI.VER.')
        ..addOption('dbaccess-config', help: 'Path to the external dbaccess.ini file.'),
    )
    ..addCommand('batch');

  late ArgResults parsed;
  try {
    parsed = parser.parse(arguments);
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    stderr.writeln(parser.usage);
    exitCode = 64;
    return;
  }

  if (parsed['help'] as bool || parsed.command == null) {
    stdout.writeln('PDF document generator');
    stdout.writeln(parser.usage);
    return;
  }

  switch (parsed.command!.name) {
    case 'inspect':
      _inspect(parsed.command!);
      break;
    case 'inspect-dat':
      _inspectDat(parsed.command!);
      break;
    case 'inspect-hed-state':
      _inspectHedState(parsed.command!);
      break;
    case 'render':
      await _render(parsed.command!);
      break;
    case 'batch':
      _log.warning('Batch execution is not implemented yet. No PDF was created.');
      exitCode = 78;
      break;
    default:
      stderr.writeln('Unknown command.');
      exitCode = 64;
  }
}

void _inspect(ArgResults arguments) {
  final input = arguments['input'] as String?;
  if (input == null || input.isEmpty) {
    stderr.writeln('Missing required option: --input <REQ-or-R-ID-file>');
    exitCode = 64;
    return;
  }
  try {
    final bytes = File(input).readAsBytesSync();
    final envelope = TDbRequestEnvelope.parse(bytes, sourceName: input);
    final root = Tpf0Reader(
      envelope.payload,
      sourceName: '$input#TPF0',
    ).readObject();
    final result = <String, Object?>{
      'source': input,
      'envelope': {
        'signature': envelope.signature,
        'prefixHex': _hex(envelope.prefix),
        'markerHex': _hex(envelope.marker),
        'payloadBytes': envelope.payload.length,
      },
      'component': {
        'class': root.className,
        'name': root.componentName,
        'properties': _jsonValue(root.properties),
      },
    };
    if (arguments['typed'] as bool) {
      final request = TDbRequest.fromComponent(root);
      result['request'] = {
        'selectCount': request.select.length,
        'fromCount': request.from.length,
        'whereCount': request.where.length,
        'groupCount': request.group.length,
        'orderCount': request.order.length,
        'compiled': request.compiled,
        'autoJoin': request.autoJoin,
        'select': _jsonValue(request.select),
        'from': _jsonValue(request.from),
        'where': _jsonValue(request.where),
        'group': _jsonValue(request.group),
        'order': _jsonValue(request.order),
      };
    }
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(result));
  } on Object catch (error) {
    _log.severe('Could not inspect input: $error');
    exitCode = 65;
  }
}

void _inspectHedState(ArgResults arguments) {
  final input = arguments['input'] as String?;
  if (input == null || input.isEmpty) {
    stderr.writeln('Missing required option: --input <HED-file>');
    exitCode = 64;
    return;
  }

  try {
    final bytes = File(input).readAsBytesSync();
    final stream = HedReader(bytes, sourceName: input).read();
    final records = stream.records.toList(growable: false);
    final counts = <String, int>{};
    for (final record in records) {
      final id = '0x\${record.id.toRadixString(16).padLeft(4, '0').toUpperCase()}';
      counts.update(id, (value) => value + 1, ifAbsent: () => 1);
    }

    final c042Codes = <String, int>{};
    for (final record in records.where((item) => item.id == HedC042TextRecord.recordId)) {
      final item = HedC042TextRecord.fromRecord(record, sourceName: input);
      final key = item.rawCode.toString();
      c042Codes.update(key, (value) => value + 1, ifAbsent: () => 1);
    }

    final c019Variants = <String, int>{};
    for (final record in records.where((item) => item.id == HedC019Record.recordId)) {
      final item = HedC019Record.fromRecord(record, sourceName: input);
      final key = '0x\${item.variantTag.toRadixString(16).padLeft(4, '0').toUpperCase()}';
      c019Variants.update(key, (value) => value + 1, ifAbsent: () => 1);
    }

    final zeroRegionLengths = <String, int>{};
    for (final region in stream.zeroRegions) {
      final key = region.length.toString();
      zeroRegionLengths.update(key, (value) => value + 1, ifAbsent: () => 1);
    }

    final snapshots = const HedStateSnapshotAnalyzer().analyze(stream);
    stdout.writeln(const JsonEncoder.withIndent('  ').convert({
      'source': input,
      'fileLength': stream.length,
      'recordCount': records.length,
      'zeroRegionCount': stream.zeroRegions.length,
      'recordCounts': counts,
      'c040Count': records.where((item) => item.id == HedC040StateRecord.recordId).length,
      'c041Count': records.where((item) => item.id == HedC041ExpressionReference.recordId).length,
      'c042FirstWordFrequency': c042Codes,
      'c019VariantFrequency': c019Variants,
      'zeroRegionLengthFrequency': zeroRegionLengths,
      'stateSnapshots': snapshots.map((item) => item.toJson()).toList(),
      'notes': [
        'C040 WORD и C041 параметры выведены без семантических имён.',
        'Нулевые области сохранены как непрозрачные участки, не как доказанное выравнивание.',
        'Соседство записей не означает границу абзаца, строки или страницы.',
      ],
    }));
  } on Object catch (error) {
    _log.severe('Could not inspect HED state: $error');
    exitCode = 65;
  }
}

void _inspectDat(ArgResults arguments) {
  final input = arguments['input'] as String?;
  if (input == null || input.isEmpty) {
    stderr.writeln('Missing required option: --input <DAT-file>');
    exitCode = 64;
    return;
  }
  final minLength = int.tryParse(arguments['min-string-length'] as String);
  if (minLength == null || minLength < 1) {
    stderr.writeln('--min-string-length must be a positive integer');
    exitCode = 64;
    return;
  }
  try {
    final bytes = File(input).readAsBytesSync();
    final result = const ClientDataSetDatProbe().inspect(
      bytes,
      sourceName: input,
    );
    stdout.writeln(const JsonEncoder.withIndent('  ').convert({
      'source': input,
      'format': 'ClientDataSet DAT probe (not a decoded dataset)',
      'fileLength': result.fileLength,
      'opaqueHeaderHex': result.headerHex,
      'printableAsciiRuns': result.printableRuns
          .where((run) => run.value.length >= minLength)
          .map((run) => {'offset': run.offset, 'value': run.value})
          .toList(),
    }));
  } on Object catch (error) {
    _log.severe('Could not inspect DAT input: $error');
    exitCode = 65;
  }
}

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

Object? _jsonValue(Object? value) {
  if (value == null || value is bool || value is num || value is String) {
    return value;
  }
  if (value is Map<String, Object?>) {
    return value.map((key, item) => MapEntry(key, _jsonValue(item)));
  }
  if (value is List<Object?>) {
    return value.map(_jsonValue).toList();
  }
  if (value is Tpf0Collection) {
    return value.items.map(_jsonValue).toList();
  }
  if (value is Tpf0SetValue) return value.identifiers;
  if (value is Tpf0AnsiString) {
    return {'kind': 'ansi', 'base64': base64.encode(value.bytes)};
  }
  if (value is Tpf0BinaryValue) {
    return {'kind': 'binary', 'base64': base64.encode(value.bytes)};
  }
  if (value is Tpf0RawValue) {
    return {'kind': value.tag.name, 'base64': base64.encode(value.bytes)};
  }
  if (value is Tpf0NilValue) return {'kind': 'nil'};
  return {'kind': 'unsupported', 'type': value.runtimeType.toString()};
}


Future<void> _render(ArgResults arguments) async {
  final sourceType = (arguments['source-type'] as String?)?.trim();
  final sourceId = int.tryParse(arguments['source-id'] as String? ?? '');
  final output = (arguments['output'] as String?)?.trim();
  final configDirectory = (arguments['config-dir'] as String?)?.trim();
  final dbAccessFile = (arguments['dbaccess-config'] as String?)?.trim();

  if (sourceType != 'TEMPLATE') {
    stderr.writeln('Unsupported source type. Expected TEMPLATE.');
    exitCode = 64;
    return;
  }
  if (sourceId == null || sourceId <= 0) {
    stderr.writeln('Missing or invalid --source-id. A positive TEMPLATE_ID is required.');
    exitCode = 64;
    return;
  }
  if (output == null || output.isEmpty) {
    stderr.writeln('Missing required option: --output <file.pdf>');
    exitCode = 64;
    return;
  }

  try {
    final result = await TemplateRenderService(
      configDirectory: configDirectory?.isEmpty == true ? null : configDirectory,
      dbAccessFile: dbAccessFile?.isEmpty == true ? null : dbAccessFile,
    ).render(
      source: DocumentSourceRef.template(sourceId),
      outputPath: output,
    );
    stdout.writeln(const JsonEncoder.withIndent('  ').convert({
      'success': true,
      'source': 'TEMPLATE:$sourceId',
      'output': result.outputPath,
      'pages': result.pageCount,
      'diagnostics': result.diagnostics.map((item) => item.toString()).toList(),
    }));
    exitCode = result.hasErrors ? 1 : 0;
  } on Object catch (error) {
    stderr.writeln('PDF generation failed: $error');
    exitCode = 1;
  }
}
