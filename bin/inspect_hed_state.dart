import 'dart:convert';
import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/hed_c019_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c040_state_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c041_expression_reference.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c042_text_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_state_snapshot_analyzer.dart';

/// Изолированная консольная диагностика HED без загрузки Flutter UI.
void main(List<String> arguments) {
  final input = _readInput(arguments);
  if (input == null) {
    stderr.writeln(
      'Использование: dart run bin/inspect_hed_state.dart --input <файл.HED>',
    );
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
        'C040 WORD и C041 параметры выведены без семантических имён.',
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

String? _readInput(List<String> arguments) {
  for (var index = 0; index < arguments.length; index++) {
    final argument = arguments[index];
    if (argument == '--input' || argument == '-i') {
      if (index + 1 < arguments.length) return arguments[index + 1];
      return null;
    }
    if (argument.startsWith('--input=')) {
      return argument.substring('--input='.length);
    }
  }
  return null;
}

String _hexWord(int value) =>
    '0x${value.toRadixString(16).padLeft(4, '0').toUpperCase()}';
