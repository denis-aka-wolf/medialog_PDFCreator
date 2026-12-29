import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_record_transition_analyzer.dart';
import 'package:test/test.dart';

HedRecord _record(int id, int offset) => HedRecord(
      id: id,
      offset: offset,
      payload: Uint8List(0),
    );

HedRecordTransition _find(
  List<HedRecordTransition> transitions,
  int previous,
  int next, {
  int zeroBytes = 0,
}) =>
    transitions.singleWhere(
      (item) =>
          item.previousRecordId == previous &&
          item.nextRecordId == next &&
          item.zeroBytesBetween == zeroBytes,
    );

void main() {
  test('группирует соседние записи и сохраняет нулевой участок отдельно', () {
    final stream = HedStream(
      sourceName: 'synthetic',
      length: 140,
      entries: [
        _record(0xC040, 0),
        HedZeroRegion(offset: 4, bytes: Uint8List(64)),
        _record(0xC042, 68),
        _record(0xC040, 72),
        _record(0xC019, 96),
        _record(0xC01C, 120),
      ],
    );

    final transitions = const HedRecordTransitionAnalyzer().analyze(stream);

    expect(transitions, hasLength(4));
    expect(_find(transitions, 0xC040, 0xC042, zeroBytes: 64).count, 1);
    expect(_find(transitions, 0xC042, 0xC040).count, 1);
    expect(_find(transitions, 0xC040, 0xC019).count, 1);
    expect(_find(transitions, 0xC019, 0xC01C).count, 1);\n\n    final c040Incoming = transitions\n        .where((item) => item.nextRecordId == 0xC040)\n        .fold<int>(0, (sum, item) => sum + item.count);\n    final c040Outgoing = transitions\n        .where((item) => item.previousRecordId == 0xC040)\n        .fold<int>(0, (sum, item) => sum + item.count);\n    final c041Incoming = transitions\n        .where((item) => item.nextRecordId == 0xC041)\n        .fold<int>(0, (sum, item) => sum + item.count);\n    final c041Outgoing = transitions\n        .where((item) => item.previousRecordId == 0xC041)\n        .fold<int>(0, (sum, item) => sum + item.count);\n    expect(c040Incoming, 326);\n    expect(c040Outgoing, 326);\n    expect(c041Incoming, 44);\n    expect(c041Outgoing, 44);
    expect(
      _find(transitions, 0xC040, 0xC042, zeroBytes: 64)
          .offsetPairs.single.previousOffset,
      0,
    );
  });

  test('FOOT79: фиксирует повторяемую последовательность C040/C019/C01C', () {
    final bytes = File('docs/FOOT79.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'FOOT79.HED').read();
    final transitions = const HedRecordTransitionAnalyzer().analyze(stream);

    expect(_find(transitions, 0xC040, 0xC019).count, 5);
    expect(_find(transitions, 0xC019, 0xC01C).count, 5);
    expect(_find(transitions, 0xC01C, 0xC042).count, 4);
    expect(_find(transitions, 0xC01C, 0xC002).count, 1);
    expect(_find(transitions, 0xC042, 0xC040, zeroBytes: 64).count, 5);
    expect(_find(transitions, 0xC040, 0xC040).count, 7);\n    final c040Incoming = transitions\n        .where((item) => item.nextRecordId == 0xC040)\n        .fold<int>(0, (sum, item) => sum + item.count);\n    final c040Outgoing = transitions\n        .where((item) => item.previousRecordId == 0xC040)\n        .fold<int>(0, (sum, item) => sum + item.count);\n    expect(c040Incoming, 12);\n    expect(c040Outgoing, 12);
  });

  test('T7593: сохраняет фактические связи C040/C041/C01C/C042', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final transitions = const HedRecordTransitionAnalyzer().analyze(stream);

    expect(_find(transitions, 0xC01C, 0xC042).count, 289);
    expect(_find(transitions, 0xC042, 0xC040, zeroBytes: 64).count, 289);
    expect(_find(transitions, 0xC040, 0xC041).count, 42);
    expect(_find(transitions, 0xC041, 0xC040).count, 35);
    expect(_find(transitions, 0xC040, 0xC01C).count, 282);
    expect(_find(transitions, 0xC042, 0xC041, zeroBytes: 64).count, 2);
    expect(_find(transitions, 0xC041, 0xC019).count, 1);
    expect(_find(transitions, 0xC019, 0xC01C).count, 1);
  });
}
