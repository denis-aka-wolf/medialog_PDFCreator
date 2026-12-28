import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_c019_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

HedRecord _record(int tag, int wordCount) {
  final payload = Uint8List(wordCount * 2);
  for (var index = 0; index < wordCount; index++) {
    final value = index == 0 ? tag : index;
    payload[index * 2] = value & 0xFF;
    payload[index * 2 + 1] = (value >> 8) & 0xFF;
  }
  return HedRecord(id: 0xC019, offset: 0, payload: payload);
}

void main() {
  test('распознаёт пять наблюдавшихся пар маркера C019 и количества WORD', () {
    final cases = [
      (1, 6, 12),
      (3, 16, 32),
      (4, 21, 42),
      (0x3F03, 16, 32),
      (0x3F05, 26, 52),
    ];

    for (final (tag, wordCount, byteLength) in cases) {
      final record = _record(tag, wordCount);
      final parsed = HedC019Record.fromRecord(record);

      expect(parsed.variantTag, tag);
      expect(parsed.words, hasLength(wordCount));
      expect(parsed.rawPayload, hasLength(byteLength));
      expect(parsed.matchesObservedLayout, isTrue);
    }
  });

  test('читает два исторических варианта полезной нагрузки C019 из FOOT79', () {
    final bytes = File('docs/FOOT79.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'FOOT79.HED').read();
    final records = stream.records.where((record) => record.id == 0xC019).toList();

    expect(records.where((record) => record.payload.length == 32), hasLength(3));
    expect(records.where((record) => record.payload.length == 52), hasLength(2));
    for (final record in records) {
      final parsed = HedC019Record.fromRecord(record, sourceName: 'FOOT79.HED');
      expect(parsed.matchesObservedLayout, isTrue);
    }
    expect(
      records.map((record) => HedC019Record.fromRecord(record).variantTag).toSet(),
      {0x3F03, 0x3F05},
    );
  });

  test('сохраняет неизвестный маркер C019 и количество WORD без догадок', () {
    final parsed = HedC019Record.fromRecord(_record(99, 3));

    expect(parsed.variantTag, 99);
    expect(parsed.words, [99, 1, 2]);
    expect(parsed.matchesObservedLayout, isFalse);
  });

  test('отклоняет неполный WORD в C019', () {
    final record = HedRecord(
      id: 0xC019,
      offset: 0,
      payload: Uint8List.fromList([1, 0, 0xFF]),
    );

    expect(
      () => HedC019Record.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });

  test('отклоняет запись с другим идентификатором', () {
    final record = HedRecord(
      id: 0xC020,
      offset: 0,
      payload: Uint8List.fromList([1, 0]),
    );

    expect(
      () => HedC019Record.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });
}
