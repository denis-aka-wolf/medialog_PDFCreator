import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_c040_state_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

HedRecord _record(List<int> words) {
  final payload = Uint8List(words.length * 2);
  for (var index = 0; index < words.length; index++) {
    payload[index * 2] = words[index] & 0xFF;
    payload[index * 2 + 1] = (words[index] >> 8) & 0xFF;
  }
  return HedRecord(id: 0xC040, offset: 0x80, payload: payload);
}

void main() {
  test('сохраняет десять WORD C040 в исходном порядке', () {
    final words = [0, 1, 2, 3, 0x7FFF, 0x8000, 0xFFFF, 7, 8, 9];
    final parsed = HedC040StateRecord.fromRecord(_record(words));

    expect(parsed.words, words);
    expect(parsed.words, hasLength(10));
    expect(parsed.rawPayload, hasLength(20));
  });

  test('отклоняет C040 с неверной длиной payload', () {
    final record = HedRecord(
      id: 0xC040,
      offset: 12,
      payload: Uint8List.fromList([0, 0, 1, 0]),
    );

    expect(
      () => HedC040StateRecord.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });

  test('отклоняет запись с другим идентификатором', () {
    final record = HedRecord(
      id: 0xC041,
      offset: 12,
      payload: Uint8List(20),
    );

    expect(
      () => HedC040StateRecord.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });

  test('в HEAD79, FOOT79 и T7593 все C040 имеют десять WORD', () {
    const expectedCounts = {
      'HEAD79.HED': 1,
      'FOOT79.HED': 12,
      'T7593.HED': 326,
    };

    for (final entry in expectedCounts.entries) {
      final bytes = File('docs/${entry.key}').readAsBytesSync();
      final stream = HedReader(bytes, sourceName: entry.key).read();
      final records = stream.records.where((record) => record.id == 0xC040).toList();
      final parsed = records
          .map((record) => HedC040StateRecord.fromRecord(
                record,
                sourceName: entry.key,
              ))
          .toList();

      expect(parsed, hasLength(entry.value));
      expect(parsed.every((record) => record.words.length == 10), isTrue);
      expect(parsed.every((record) => record.rawPayload.length == 20), isTrue);
    }
  });
}
