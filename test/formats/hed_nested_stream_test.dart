import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/binary/binary_format_exception.dart';
import 'package:medialog_pdf_creator/src/formats/hed_nested_stream.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

void main() {
  test('reads a C04B nested stream using its DWORD byte length', () {
    final inner = <int>[
      0x01, 0xC0, 0x00, 0x00,
      0x02, 0xC0, 0x00, 0x00,
    ];
    final payload = <int>[
      inner.length, 0, 0, 0,
      ...inner,
    ];
    final wrapper = HedRecord(
      id: 0xC04B,
      offset: 100,
      payload: Uint8List.fromList(payload),
    );

    final result = const HedNestedStreamReader()
        .read(wrapper, sourceName: 'TEM4890.HED');

    expect(result.declaredLength, inner.length);
    expect(result.stream.length, inner.length);
    expect(result.stream.records.map((record) => record.id), [0xC001, 0xC002]);
  });

  test('accepts C04D as the same observed nested-stream envelope', () {
    final inner = [0x01, 0xC0, 0x00, 0x00];
    final wrapper = HedRecord(
      id: 0xC04D,
      offset: 20,
      payload: Uint8List.fromList([4, 0, 0, 0, ...inner]),
    );

    final result = const HedNestedStreamReader().read(wrapper);

    expect(result.stream.records.single.id, 0xC001);
  });

  test('rejects a wrapper with a mismatched inner length', () {
    final wrapper = HedRecord(
      id: 0xC04B,
      offset: 0,
      payload: Uint8List.fromList([5, 0, 0, 0, 0x01, 0xC0, 0, 0]),
    );

    expect(
      () => const HedNestedStreamReader().read(wrapper),
      throwsA(isA<BinaryFormatException>()),
    );
  });

  test('rejects other record identifiers', () {
    final wrapper = HedRecord(
      id: 0xC04C,
      offset: 0,
      payload: Uint8List.fromList([0, 0, 0, 0]),
    );

    expect(
      () => const HedNestedStreamReader().read(wrapper),
      throwsA(isA<BinaryFormatException>()),
    );
  });

  test('rejects a truncated length prefix', () {
    final wrapper = HedRecord(
      id: 0xC04B,
      offset: 0,
      payload: Uint8List.fromList([1, 0, 0]),
    );

    expect(
      () => const HedNestedStreamReader().read(wrapper),
      throwsA(isA<BinaryFormatException>()),
    );
  });
}
