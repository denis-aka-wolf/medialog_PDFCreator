import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_state_snapshot_analyzer.dart';
import 'package:test/test.dart';

HedRecord _record(int id, int offset, List<int> payload) => HedRecord(
      id: id,
      offset: offset,
      payload: Uint8List.fromList(payload),
    );

List<int> _words(List<int> values) => [
      for (final value in values) value & 0xFF,
      for (final value in values) (value >> 8) & 0xFF,
    ];

void main() {
  test('сохраняет WORD C040/C041 и контекст через нулевую область', () {
    final c040Words = List<int>.generate(10, (index) => index + 100);
    final c041Words = [283, 0, 2, 1, 42, 40];
    final stream = HedStream(
      sourceName: 'synthetic',
      length: 64 + 4 + 20 + 4 + 13 + 4,
      entries: [
        _record(0xC042, 0, [0x90, 0x00]),
        HedZeroRegion(offset: 6, bytes: Uint8List(64)),
        _record(0xC040, 70, _words(c040Words)),
        _record(0xC041, 94, [..._words(c041Words), 1]),
        _record(0xC01C, 111, []),
      ],
    );

    final snapshots = const HedStateSnapshotAnalyzer().analyze(stream);

    expect(snapshots, hasLength(2));
    expect(snapshots[0].words, c040Words);
    expect(snapshots[0].previousRecordId, 0xC042);
    expect(snapshots[0].zeroBytesBefore, 64);
    expect(snapshots[0].nextRecordId, 0xC041);
    expect(snapshots[1].expressionIndex, 283);
    expect(snapshots[1].expressionParameters, [0, 2, 1, 42, 40]);
    expect(snapshots[1].expressionMarker, 1);
    expect(snapshots[1].previousRecordId, 0xC040);
    expect(snapshots[1].nextRecordId, 0xC01C);
    expect(snapshots[1].toJson()['recordId'], '0xC041');
  });

  test('T7593: снимки покрывают все C040 и C041', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final snapshots = const HedStateSnapshotAnalyzer().analyze(stream);

    expect(snapshots.where((item) => item.recordId == 0xC040), hasLength(326));
    expect(snapshots.where((item) => item.recordId == 0xC041), hasLength(44));
    expect(snapshots.every((item) => item.previousRecordId != null), isTrue);
    expect(snapshots.every((item) => item.nextRecordId != null), isTrue);
    expect(
      snapshots.where((item) => item.recordId == 0xC040).every(
            (item) => item.words?.length == 10,
          ),
      isTrue,
    );
    expect(
      snapshots.where((item) => item.recordId == 0xC041).every(
            (item) =>
                item.expressionParameters?.length == 5 &&
                item.expressionMarker == 1,
          ),
      isTrue,
    );
  });
}
