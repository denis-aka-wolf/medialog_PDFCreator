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
  test('recognizes the three observed C019 tag and WORD-count pairs', () {
    final cases = [
      (1, 6, 12),
      (3, 16, 32),
      (4, 21, 42),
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

  test('preserves an unknown C019 tag and word count without guessing', () {
    final parsed = HedC019Record.fromRecord(_record(99, 3));

    expect(parsed.variantTag, 99);
    expect(parsed.words, [99, 1, 2]);
    expect(parsed.matchesObservedLayout, isFalse);
  });

  test('rejects a partial WORD in C019', () {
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

  test('rejects records with a different identifier', () {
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
