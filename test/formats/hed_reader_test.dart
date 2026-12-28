import 'package:medialog_pdf_creator/src/binary/binary_format_exception.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

void main() {
  test('reads records and preserves an opaque zero region', () {
    final stream = <int>[
      0x01, 0xC0, 0x02, 0x00, 0xAA, 0xBB, // C001, two payload bytes
      ...List<int>.filled(64, 0),
      0x02, 0xC0, 0x00, 0x00, // C002, empty payload
    ];

    final result = HedReader(stream, sourceName: 'HEAD79.HED').read();

    expect(result.length, stream.length);
    expect(result.records.map((record) => record.id), [0xC001, 0xC002]);
    expect(result.records.first.offset, 0);
    expect(result.records.first.payloadOffset, 4);
    expect(result.records.first.payload, [0xAA, 0xBB]);
    expect(result.zeroRegions, hasLength(1));
    expect(result.zeroRegions.single.offset, 6);
    expect(result.zeroRegions.single.length, 64);
    expect(result.records.last.offset, 70);
  });

  test('preserves unknown record identifiers and binary payloads', () {
    final result = HedReader([
      0x34, 0x12, 0x03, 0x00, 0x00, 0xFF, 0x7E,
    ]).read();

    expect(result.records.single.id, 0x1234);
    expect(result.records.single.payload, [0x00, 0xFF, 0x7E]);
  });

  test('preserves a zero identifier when its declared payload is non-empty', () {
    final result = HedReader([0, 0, 2, 0, 0xAA, 0xBB]).read();

    expect(result.records.single.id, 0);
    expect(result.records.single.payload, [0xAA, 0xBB]);
    expect(result.zeroRegions, isEmpty);
  });

  test('rejects an incomplete record header', () {
    expect(
      () => HedReader([0x01, 0xC0, 0x00]).read(),
      throwsA(isA<BinaryFormatException>()),
    );
  });

  test('rejects a payload that extends beyond the input', () {
    expect(
      () => HedReader([0x01, 0xC0, 0x04, 0x00, 0xAA, 0xBB]).read(),
      throwsA(isA<BinaryFormatException>()),
    );
  });

  test('preserves a short all-zero tail without assigning it meaning', () {
    final result = HedReader([
      0x02, 0xC0, 0x00, 0x00,
      0, 0, 0,
    ]).read();

    expect(result.records.single.id, 0xC002);
    expect(result.zeroRegions.single.offset, 4);
    expect(result.zeroRegions.single.length, 3);
  });
}
