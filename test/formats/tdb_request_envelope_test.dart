import 'dart:convert';

import 'package:medialog_pdf_creator/src/binary/binary_format_exception.dart';
import 'package:medialog_pdf_creator/src/formats/tdb_request_envelope.dart';
import 'package:test/test.dart';

void main() {
  List<int> makeEnvelope(List<int> payload, {int? declaredLength}) {
    return <int>[
      0xff, 0x0a, 0x00,
      ...ascii.encode('TDBREQUEST'),
      0x00,
      0x30, 0x10,
      ...(declaredLength ?? payload.length)
          .toUnsigned(32)
          .toRadixString(16)
          .padLeft(8, '0')
          .replaceAllMapped(
            RegExp(r'..'),
            (match) => match.group(0)!,
          )
          .isEmpty
          ? <int>[]
          : <int>[],
      ...payload,
    ];
  }

  List<int> envelope(List<int> payload, {int? declaredLength}) {
    final length = declaredLength ?? payload.length;
    return <int>[
      0xff, 0x0a, 0x00,
      ...ascii.encode('TDBREQUEST'),
      0x00,
      0x30, 0x10,
      length & 0xff,
      (length >> 8) & 0xff,
      (length >> 16) & 0xff,
      (length >> 24) & 0xff,
      ...payload,
    ];
  }

  group('TDbRequestEnvelope', () {
    test('parses the observed wrapper and preserves opaque header bytes', () {
      final result = TDbRequestEnvelope.parse(
        envelope(ascii.encode('TPF0payload')),
        sourceName: 'fixture.req',
      );

      expect(result.signature, 'TDBREQUEST');
      expect(result.prefix, [0xff, 0x0a, 0x00]);
      expect(result.marker, [0x30, 0x10]);
      expect(ascii.decode(result.payload), 'TPF0payload');
    });

    test('rejects a mismatched declared payload length', () {
      expect(
        () => TDbRequestEnvelope.parse(
          envelope(ascii.encode('TPF0'), declaredLength: 99),
          sourceName: 'bad.req',
        ),
        throwsA(isA<BinaryFormatException>()),
      );
    });

    test('rejects a non-TPF0 payload', () {
      expect(
        () => TDbRequestEnvelope.parse(envelope(ascii.encode('NOPE'))),
        throwsA(isA<BinaryFormatException>()),
      );
    });
  });
}
