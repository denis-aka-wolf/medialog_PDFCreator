import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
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

/// Чистый Dart CLI. Flutter используется только в отдельном GUI-приложении,
/// которому CLI делегирует команду render.
Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Показать справку.')
    ..addCommand(
      'inspect',
      ArgParser()
        ..addOption('input', abbr: 'i', help: 'Файл REQ или R<ID>.')
        ..addFlag('typed', defaultsTo: false, help: 'Добавить типизированное представление TDBREQUEST.'),
    )
    ..addCommand(
      'inspect-hed-state',
      ArgParser()..addOption('input', abbr: 'i', help: 'Файл HED.'),
    )
    ..addCommand(
      'inspect-dat',
      ArgParser()
        ..addOption('input', abbr: 'i', help: 'Файл DAT.')
        ..addOption('min-string-length', defaultsTo: '3', help: 'Минимальная длина печатной ASCII-строки.'),
    )
    ..addCommand(
      'render',
      ArgParser()
        ..addOption('source-type', defaultsTo: 'TEMPLATE')
        ..addOption('source-id')
        ..addOption('output', abbr: 'o')
        ..addOption('config-dir')
        ..addOption('medialog-dir')
        ..addOption('basefiles-dir')
        ..addOption('dbaccess-config')
        ..addOption('app-path', help: 'Путь к medialog_pdf_creator.exe.'),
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
    stdout.writeln('Medialog PDF Creator CLI');
    stdout.writeln(parser.usage);
    return;
  }

  final command = parsed.command!;
  switch (command.name) {
    case 'inspect':
      _inspect(command);
      return;
    case 'inspect-hed-state':
      _inspectHedState(command);
      return;
    case 'inspect-dat':
      _inspectDat(command);
      return;
    case 'render':
      await _render(command);
      return;
    case 'batch':
      stderr.writeln('Пакетная обработка не реализована.');
      exitCode = 78;
      return;
    default:
      stderr.writeln('Неизвестная команда.');
      exitCode = 64;
  }
}

void _inspect(ArgResults arguments) {
  final input = arguments['input'] as String?;
  if (input == null || input.isEmpty) {
    stderr.writeln('Не указан обязательный параметр --input <REQ-файл>.');
    exitCode = 64;
    return;
  }
  try {
    final bytes = File(input).readAsBytesSync();
    final envelope = TDbRequestEnvelope.parse(bytes, sourceName: input);
    final root = Tpf0Reader(envelope.payload, sourceName: '$input#TPF0').readObject();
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
    stderr.writeln('Не удалось разобрать REQ: $error');
    exitCode = 65;
  }
}

void _inspectHedState(ArgResults arguments) {
  final input = arguments['input'] as String?;
  if (input == null || input.isEmpty) {
    stderr.writeln('Не указан обязательный параметр --input <HED-файл>.');
    exitCode = 64;
    return;
  }
  try {
    final bytes = File(input).readAsBytesSync();
    final stream = HedReader(bytes, sourceName: input).read();
    final records = stream.records.toList(growable: false);
    final counts = <String, int>{};
    for (final record in records) {
      final id = _hexWord(record.id);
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
      final key = _hexWord(item.variantTag);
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
        'Поля C040 WORD и параметры C041 сохранены без семантических имён.',
        'Нулевые области сохранены как непрозрачные участки, не как доказанное выравнивание.',
        'Соседство записей не означает границу абзаца, строки или страницы.',
      ],
    }));
  } on Object catch (error, stackTrace) {
    stderr.writeln('Не удалось разобрать HED: $error');
    stderr.writeln(stackTrace);
    exitCode = 65;
  }
}

void _inspectDat(ArgResults arguments) {
  final input = arguments['input'] as String?;
  if (input == null || input.isEmpty) {
    stderr.writeln('Не указан обязательный параметр --input <DAT-файл>.');
    exitCode = 64;
    return;
  }
  final minLength = int.tryParse(arguments['min-string-length'] as String);
  if (minLength == null || minLength < 1) {
    stderr.writeln('--min-string-length должен быть положительным целым числом.');
    exitCode = 64;
    return;
  }
  try {
    final bytes = File(input).readAsBytesSync();
    final result = const ClientDataSetDatProbe().inspect(bytes, sourceName: input);
    stdout.writeln(const JsonEncoder.withIndent('  ').convert({
      'source': input,
      'format': 'ClientDataSet DAT probe (не декодированный набор данных)',
      'fileLength': result.fileLength,
      'opaqueHeaderHex': result.headerHex,
      'printableAsciiRuns': result.printableRuns
          .where((run) => run.value.length >= minLength)
          .map((run) => {'offset': run.offset, 'value': run.value})
          .toList(),
    }));
  } on Object catch (error) {
    stderr.writeln('Не удалось исследовать DAT: $error');
    exitCode = 65;
  }
}

Future<void> _render(ArgResults arguments) async {
  final sourceType = (arguments['source-type'] as String?)?.trim() ?? 'TEMPLATE';
  final sourceId = int.tryParse(arguments['source-id'] as String? ?? '');
  final output = (arguments['output'] as String?)?.trim();
  if (sourceType != 'TEMPLATE' || sourceId == null || sourceId <= 0 || output == null || output.isEmpty) {
    stderr.writeln('Использование: render --source-type TEMPLATE --source-id <ID> --output <file.pdf>');
    exitCode = 64;
    return;
  }

  final explicitAppPath = (arguments['app-path'] as String?)?.trim();
  final appPath = explicitAppPath?.isNotEmpty == true
      ? explicitAppPath!
      : _findGuiApplication();
  if (appPath == null || !File(appPath).existsSync()) {
    stderr.writeln('Не найден medialog_pdf_creator.exe. Положите CLI рядом с GUI-приложением или укажите --app-path.');
    exitCode = 69;
    return;
  }

  final forwarded = <String>[
    'render',
    '--source-type', sourceType,
    '--source-id', sourceId.toString(),
    '--output', output,
  ];
  final forwardedOptions = <String, String?>{
    'config-dir': arguments['config-dir'] as String?,
    'medialog-dir': arguments['medialog-dir'] as String?,
    'basefiles-dir': arguments['basefiles-dir'] as String?,
    'dbaccess-config': arguments['dbaccess-config'] as String?,
  };
  for (final pair in forwardedOptions.entries) {
    if (pair.value?.trim().isNotEmpty == true) {
      forwarded.addAll(['--${pair.key}', pair.value!.trim()]);
    }
  }

  try {
    final process = await Process.start(appPath, forwarded, runInShell: false);
    final stdoutFuture = stdout.addStream(process.stdout);
    final stderrFuture = stderr.addStream(process.stderr);
    final code = await process.exitCode;
    await stdoutFuture;
    await stderrFuture;
    exitCode = code;
  } on Object catch (error) {
    stderr.writeln('Не удалось запустить генератор PDF: $error');
    exitCode = 1;
  }
}

String? _findGuiApplication() {
  // CLI build bundle lives under <release>/cli_runtime/bin. Walk upward
  // so the GUI executable can remain at the release root.
  var directory = File(Platform.resolvedExecutable).parent;
  for (var depth = 0; depth < 5; depth++) {
    final bundled = File(
      '${directory.path}${Platform.pathSeparator}medialog_pdf_creator.exe',
    );
    if (bundled.existsSync()) return bundled.path;
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }

  // При запуске через dart run ищем GUI-сборку в стандартном каталоге Flutter.
  final current = Directory.current;
  final candidates = [
    File('${current.path}${Platform.pathSeparator}build${Platform.pathSeparator}windows${Platform.pathSeparator}x64${Platform.pathSeparator}runner${Platform.pathSeparator}Release${Platform.pathSeparator}medialog_pdf_creator.exe'),
    File('${current.path}${Platform.pathSeparator}build${Platform.pathSeparator}windows${Platform.pathSeparator}runner${Platform.pathSeparator}Release${Platform.pathSeparator}medialog_pdf_creator.exe'),
  ];
  for (final candidate in candidates) {
    if (candidate.existsSync()) return candidate.path;
  }
  return null;
}

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

String _hexWord(int value) =>
    '0x${value.toRadixString(16).padLeft(4, '0').toUpperCase()}';

Object? _jsonValue(Object? value) {
  if (value == null || value is bool || value is num || value is String) return value;
  if (value is Map<String, Object?>) {
    return value.map((key, item) => MapEntry(key, _jsonValue(item)));
  }
  if (value is List<Object?>) return value.map(_jsonValue).toList();
  if (value is Tpf0Collection) return value.items.map(_jsonValue).toList();
  if (value is Tpf0SetValue) return value.identifiers;
  if (value is Tpf0AnsiString) return {'kind': 'ansi', 'base64': base64.encode(value.bytes)};
  if (value is Tpf0BinaryValue) return {'kind': 'binary', 'base64': base64.encode(value.bytes)};
  if (value is Tpf0RawValue) return {'kind': value.tag.name, 'base64': base64.encode(value.bytes)};
  if (value is Tpf0NilValue) return {'kind': 'nil'};
  return {'kind': 'unsupported', 'type': value.runtimeType.toString()};
}
