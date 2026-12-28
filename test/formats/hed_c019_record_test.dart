import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/hed_c019_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

void main() {
  test('recognizes observed C019 tag and WORD-count variants', () {
    final cases = [
      ('docs/TEM1826.HED', 1, 12, 6),
      ('docs/TEM5078.HED', 3, 32, 16),
      ('docs/TEM4892.HED', 4, 42, 21),
    ];

    for (final (path, tag, byteLength, wordCount) in cases) {
      final bytes = File(path).readAsBytesSync();
      final stream = HedReader(bytes, sourceName: path).read();
      final records = stream.records.where((record) => record.id == 0xC019);
      expect(records, isNotEmpty, reason: path);

      for (final record in records) {
        final parsed = HedC019Record.fromRecord(record, sourceName: path);
        expect(record.payload.length, byteLength, reason: path);
        expect(parsed.variantTag, tag, reason: path);
        expect(parsed.words, hasLength(wordCount), reason: path);
        expect(parsed.matchesObservedLayout, isTrue, reason: path);
        expect(parsed.rawPayload, record.payload, reason: path);
      }
    }
  });

  test('preserves an unknown C019 tag and word count without guessing', () {
    final stream = HedReader([
      0x19, 0xC0, 0x06, 0x00,
      0x63, 0x00, 0x01, 0x00, 0x02, 0x00,
    ]).read();
    final parsed = HedC019Record.fromRecord(stream.records.single);

    expect(parsed.variantTag, 99);
    expect(parsed.words, [99, 1, 2]);
    expect(parsed.matchesObservedLayout, isFalse);
  });

  test('rejects a partial WORD in C019', () {
    final stream = HedReader([
      0x19, 0xC0, 0x03, 0x00, 0x01, 0x00, 0xFF,
    ]).read();

    expect(
      () => HedC019Record.fromRecord(stream.records.single),
      throwsA(isA<Exception>()),
    );
  });
}
