import 'dart:io';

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

  test('scans the real HEAD79 sample without interpreting record payloads', () {
    final bytes = File('docs/HEAD79.HED').readAsBytesSync();
    final result = HedReader(bytes, sourceName: 'HEAD79.HED').read();

    expect(result.length, 470);
    expect(result.records, hasLength(17));
    expect(result.records.where((record) => record.id == 0xC013), hasLength(3));
    expect(result.records.where((record) => record.id == 0xC042), hasLength(1));
    expect(result.zeroRegions, hasLength(1));
    expect(result.zeroRegions.single.length, 64);
    expect(result.records.last.id, 0xC002);
  });

  test('scans the real FOOT79 sample and keeps its distinct record sequence', () {
    final bytes = File('docs/FOOT79.HED').readAsBytesSync();
    final result = HedReader(bytes, sourceName: 'FOOT79.HED').read();

    expect(result.length, 1692);
    expect(result.records, hasLength(41));
    expect(result.records.where((record) => record.id == 0xC013), hasLength(3));
    expect(result.records.where((record) => record.id == 0xC042), hasLength(5));
    expect(result.records.where((record) => record.id == 0xC040), hasLength(12));
    expect(result.records.where((record) => record.id == 0xC019), hasLength(5));
    expect(result.zeroRegions, hasLength(5));
    expect(result.zeroRegions.every((region) => region.length == 64), isTrue);
    expect(result.records.last.id, 0xC002);
  });


  test('consumes the declared external byte block after C05B', () {
    final result = HedReader([
      0x5B, 0xC0, 0x04, 0x00, // C05B, four-byte length field
      0x03, 0x00, 0x00, 0x00, // three external bytes
      0xAA, 0xBB, 0xCC,
      0x02, 0xC0, 0x00, 0x00, // next record starts after the block
    ]).read();

    final record = result.records.first;
    expect(record.id, 0xC05B);
    expect(record.offset, 0);
    expect(record.payload, [3, 0, 0, 0]);
    expect(record.externalData, [0xAA, 0xBB, 0xCC]);
    expect(record.externalDataOffset, 8);
    expect(record.nextOffset, 11);
    expect(result.records.last.id, 0xC002);
    expect(result.records.last.offset, 11);
  });

  test('consumes the declared external byte block after C05C', () {
    final result = HedReader([
      0x5C, 0xC0, 0x04, 0x00, // C05C
      0x04, 0x00, 0x00, 0x00, // four external bytes
      0x10, 0x20, 0x30, 0x40,
      0x02, 0xC0, 0x00, 0x00,
    ]).read();

    expect(result.records.first.id, 0xC05C);
    expect(result.records.first.externalData, [0x10, 0x20, 0x30, 0x40]);
    expect(result.records.last.offset, 12);
  });

  test('rejects C05B/C05C records without a four-byte length field', () {
    expect(
      () => HedReader([0x5B, 0xC0, 0x02, 0x00, 0x01, 0x00]).read(),
      throwsA(isA<BinaryFormatException>()),
    );
  });


  test('consumes the declared external byte block after C05E', () {
    final result = HedReader([
      0x5E, 0xC0, 0x04, 0x00, // C05E
      0x02, 0x00, 0x00, 0x00, // two external bytes
      0xA1, 0xB2,
      0x02, 0xC0, 0x00, 0x00,
    ]).read();

    expect(result.records.first.id, 0xC05E);
    expect(result.records.first.externalData, [0xA1, 0xB2]);
    expect(result.records.first.externalDataOffset, 8);
    expect(result.records.last.offset, 10);
  });

  test('rejects C05E without a four-byte external length field', () {
    expect(
      () => HedReader([0x5E, 0xC0, 0x02, 0x00, 0x01, 0x00]).read(),
      throwsA(isA<BinaryFormatException>()),
    );
  });

  test('rejects an external block that extends beyond the input', () {
    expect(
      () => HedReader([
        0x5C, 0xC0, 0x04, 0x00,
        0x05, 0x00, 0x00, 0x00,
        0xAA, 0xBB,
      ]).read(),
      throwsA(isA<BinaryFormatException>()),
    );
  });


  test('scans T7593 including all C05B/C05C external blocks', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final result = HedReader(bytes, sourceName: 'T7593.HED').read();

    expect(result.length, 88865);
    expect(result.records, hasLength(1142));
    expect(result.records.last.id, 0xC002);

    final c05b = result.records.where((record) => record.id == 0xC05B).toList();
    final c05c = result.records.where((record) => record.id == 0xC05C).toList();
    final c05e = result.records.where((record) => record.id == 0xC05E).toList();
    expect(c05b, hasLength(2));
    expect(c05b.map((record) => record.externalData!.length), [489, 444]);
    expect(c05c, hasLength(2));
    expect(c05c.map((record) => record.externalData!.length), [3441, 3129]);
    expect(c05e, hasLength(2));
    expect(c05e.map((record) => record.externalData!.length), [1312, 968]);
    expect(result.records.any((record) => record.externalDataOffset != null), isTrue);
  });

}
