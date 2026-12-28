import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_expression_catalog.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

void main() {
  test('matches C05B field references against the C03F catalog in T7593', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final catalog = HedExpressionCatalog.fromStream(stream);
    final textRecords = stream.records
        .where((record) => record.id == 0xC05B)
        .toList();

    expect(catalog.entries, hasLength(58));
    expect(textRecords, hasLength(2));

    final reader = const HedExternalTextReader();
    final first = reader.read(textRecords[0], catalog, sourceName: 'T7593.HED');
    final second = reader.read(textRecords[1], catalog, sourceName: 'T7593.HED');

    expect(first, hasLength(11));
    expect(second, hasLength(3));
    expect(first.take(10).every((reference) => reference.catalogIndices.isNotEmpty), isTrue);
    expect(first.last.expression, '{{R}[TQ]SL_SET_SENIOR_RECEPTIONIST_UK.medecins_id}');
    expect(first.last.catalogIndices, isEmpty);
    expect(second.every((reference) => reference.catalogIndices.isNotEmpty), isTrue);

    expect(
      catalog.indicesFor('{{R}[TQ]PMT_QUERY9.SHORT_LABEL}'),
      [259, 274, 312, 313],
    );
    expect(
      catalog.indicesFor('{{R}[T]DATA_FOR_LEGAL_REPRESENT.FAMILIYA}'),
      [280, 292, 297, 306, 309],
    );

    final c041Records = stream.records
        .where((record) => record.id == 0xC041)
        .toList();
    final activeC041 = c041Records
        .map((record) => record.payload[0] | (record.payload[1] << 8))
        .toSet();
    expect(c041Records, hasLength(44));
    expect(c041Records.where((record) => record.offset < 75214), hasLength(34));
    expect(c041Records.where((record) => record.offset >= 75214), hasLength(10));
    expect(
      activeC041.every(
        (index) => catalog.entries.any((entry) => entry.index == index),
      ),
      isTrue,
    );
    expect(activeC041, containsAll([259, 312, 313]));
    expect(activeC041, isNot(contains(274)));
  });

  test('keeps duplicate catalog indices for identical expressions', () {
    final stream = HedReader([
      0x3F, 0xC0, 0x05, 0x00, 0x01, 0x00, 0x41, 0x42, 0x00,
      0x3F, 0xC0, 0x05, 0x00, 0x02, 0x00, 0x41, 0x42, 0x00,
    ]).read();
    final catalog = HedExpressionCatalog.fromStream(stream);

    expect(catalog.indicesFor('AB'), [1, 2]);
  });

  test('rejects C03F expressions without a NUL terminator', () {
    final stream = HedReader([
      0x3F, 0xC0, 0x04, 0x00, 0x01, 0x00, 0x41, 0x42,
    ]).read();

    expect(
      () => HedExpressionCatalog.fromStream(stream),
      throwsA(isA<Exception>()),
    );
  });

  test('rejects a C05B marker without a closing brace', () {
    final record = HedRecord(
      id: 0xC05B,
      offset: 0,
      payload: Uint8List.fromList([3, 0, 0, 0]),
      externalData: Uint8List.fromList([123, 123, 82, 125, 91, 84, 81]),
      externalDataOffset: 8,
    );

    expect(
      () => const HedExternalTextReader().read(
        record,
        HedExpressionCatalog.fromStream(
          HedReader(const <int>[]).read(),
        ),
      ),
      throwsA(isA<Exception>()),
    );
  });
}
