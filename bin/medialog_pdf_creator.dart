import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request_envelope.dart';
import 'package:medialog_pdf_creator/src/formats/tpf0_reader.dart';

final _log = Logger('medialog_pdf_creator');

void main(List<String> arguments) {
  Logger.root.level = Level.INFO;
  Logger.root.onRecord.listen((record) {
    // Never log connection strings, credentials, or patient data.
    stderr.writeln('[\${record.level.name}] \${record.message}');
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
  if (value is Tpf0SetValue) {
    return value.identifiers;
  }
  if (value is Tpf0AnsiString) {
    return {'kind': 'ansi', 'base64': base64.encode(value.bytes)};
  }
  if (value is Tpf0BinaryValue) {
    return {'kind': 'binary', 'base64': base64.encode(value.bytes)};
  }
  if (value is Tpf0RawValue) {
    return {'kind': value.tag.name, 'base64': base64.encode(value.bytes)};
  }
  if (value is Tpf0NilValue) {
    return {'kind': 'nil'};
  }
  return {'kind': 'unsupported', 'type': value.runtimeType.toString()};
}
