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

HedRecord _recordFromWords(List<int> words) {
  final payload = Uint8List(words.length * 2);
  for (var index = 0; index < words.length; index++) {
    payload[index * 2] = words[index] & 0xFF;
    payload[index * 2 + 1] = (words[index] >> 8) & 0xFF;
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

  test('сверяет все пять C019 в FOOT79 с исходными WORD и смещениями', () {
    final bytes = File('docs/FOOT79.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'FOOT79.HED').read();
    final records = stream.records.where((record) => record.id == 0xC019).toList();

    expect(records.map((record) => record.offset), [568, 814, 1063, 1328, 1628]);

    const shortVariant = [
      0x3F03, 0, 0, 0, 0, 6, 0, 0, 0, 0, 9,
      65300, 65535, 64537, 65535, 7,
    ];
    const longVariantA = [
      0x3F05, 0, 0, 0, 0, 6, 0, 0, 0, 0, 9,
      354, 0, 1500, 0, 0, 2125, 0, 9000, 0, 0,
      65300, 65535, 64537, 65535, 7,
    ];
    const longVariantB = [
      0x3F05, 0, 0, 0, 0, 6, 0, 0, 0, 0, 9,
      354, 0, 1500, 0, 0, 1771, 0, 7500, 0, 0,
      65300, 65535, 64537, 65535, 7,
    ];

    final parsed = records
        .map((record) => HedC019Record.fromRecord(record, sourceName: 'FOOT79.HED'))
        .toList();

    expect(parsed.map((record) => record.words).toList(), [
      shortVariant,
      shortVariant,
      longVariantA,
      shortVariant,
      longVariantB,
    ]);
    expect(parsed.every((record) => record.matchesObservedLayout), isTrue);

    for (final record in records) {
      final index = stream.entries.indexOf(record);
      final previous = stream.entries[index - 1] as HedRecord;
      final separator = stream.entries[index + 1] as HedRecord;
      final following = stream.entries[index + 2] as HedRecord;

      expect(previous.id, 0xC040);
      expect(separator.id, 0xC01C);
      expect(following.id, anyOf(0xC042, 0xC002));
    }
  });

  test('сохраняет фактические payload варианта 0x0004 из TEM4892', () {
    const first = [
      4, 944, 0, 4000, 0, 6, 0, 0, 0, 0, 9,
      0, 32768, 0, 32768, 7, 1181, 0, 5000, 0, 0,
    ];
    const second = [
      4, 0, 0, 0, 0, 6, 0, 0, 0, 0, 9,
      0, 32768, 0, 32768, 7, 3661, 0, 15500, 0, 0,
    ];

    for (final expected in [first, first, second, second]) {
      final parsed = HedC019Record.fromRecord(_recordFromWords(expected));
      expect(parsed.variantTag, 4);
      expect(parsed.words, expected);
      expect(parsed.rawPayload, hasLength(42));
      expect(parsed.matchesObservedLayout, isTrue);
    }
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
