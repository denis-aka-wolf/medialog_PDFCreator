import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:medialog_pdf_creator/src/formats/client_dataset_dat_probe.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request_envelope.dart';
import 'package:medialog_pdf_creator/src/formats/tpf0_reader.dart';

final _log = Logger('medialog_pdf_creator');

void main(List<String> arguments) {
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
      'inspect-dat',
      ArgParser()
        ..addOption('input', abbr: 'i', help: 'DAT file to probe.')
        ..addOption('min-string-length', defaultsTo: '3',
            help: 'Minimum printable ASCII run length.'),
    )
    ..addCommand('render')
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
    stdout.writeln('Medialog PDF Creator (development scaffold)');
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
    case 'render':
      _log.warning('Rendering is not implemented yet. No PDF was created.');
      exitCode = 78;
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
