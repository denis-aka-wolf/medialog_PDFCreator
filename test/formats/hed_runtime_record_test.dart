import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';
import 'package:test/test.dart';

void main() {
  test('reads C001 leading DWORD without assuming its universal meaning', () {
    final payload = Uint8List.fromList([
      5, 0, 0, 0, 0xAA, 0xBB, 0xCC, 0xDD,
    ]);
    final record = HedRecord(id: 0xC001, offset: 0, payload: payload);
    final parsed = HedC001Header.fromRecord(record);

    expect(parsed.leadingDword, 5);
    expect(parsed.rawPayload, payload);
  });

  test('requires the observed zero-payload C01C control record', () {
    final valid = HedC01cControlRecord.fromRecord(
      HedRecord(id: 0xC01C, offset: 12, payload: Uint8List(0)),
    );
    expect(valid.rawPayload, isEmpty);

    expect(
      () => HedC01cControlRecord.fromRecord(
        HedRecord(
          id: 0xC01C,
          offset: 12,
          payload: Uint8List.fromList([1]),
        ),
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('matches the observed C001/C042 counts in HEAD79 and FOOT79', () {
    for (final sample in ['HEAD79.HED', 'FOOT79.HED']) {
      final stream = HedReader(
        File('docs/$sample').readAsBytesSync(),
        sourceName: sample,
      ).read();
      final header = HedC001Header.fromRecord(
        stream.records.firstWhere((record) => record.id == 0xC001),
        sourceName: sample,
      );
      final textCount = stream.records.where((record) => record.id == 0xC042).length;

      expect(header.leadingDword, textCount, reason: sample);
    }
  });

  test('keeps malformed C05C catalog as a diagnostic instead of losing stream inventory', () {
    final external = Uint8List(28);
    ByteData.sublistView(external).setUint16(26, 1, Endian.little);
    final payload = Uint8List(4 + external.length);
    ByteData.sublistView(payload).setUint32(0, external.length, Endian.little);
    payload.setRange(4, payload.length, external);

    final recordBytes = Uint8List(4 + payload.length);
    final recordData = ByteData.sublistView(recordBytes);
    recordData.setUint16(0, 0xC05C, Endian.little);
    recordData.setUint16(2, payload.length, Endian.little);
    recordBytes.setRange(4, recordBytes.length, payload);

    final stream = HedReader(recordBytes).read();
    final inventory = HedStreamInventory.fromStream(stream);

    expect(inventory.streams.single.recordCounts[0xC05C], 1);
    expect(inventory.streams.single.c05cResourceBlocks, isEmpty);
    expect(inventory.streams.single.c05cDiagnostics, hasLength(1));
  });
}
