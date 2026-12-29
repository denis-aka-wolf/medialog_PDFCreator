import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  test('exposes C041 parameters and marker without assigning semantics', () {
    final record = HedRecord(
      id: HedC041ExpressionReference.recordId,
      offset: 0,
      payload: Uint8List.fromList([
        0x10, 0x01,
        0x01, 0x00,
        0x02, 0x00,
        0x34, 0x12,
        0xFF, 0x00,
        0xA5, 0x00,
        0xA5,
        0xDE, 0xAD,
      ]),
    );

    final reference = HedC041ExpressionReference.fromRecord(record);

    expect(reference.index, 0x0110);
    expect(reference.numericParametersHex, [
      '0x0001',
      '0x0002',
      '0x1234',
      '0x00FF',
      '0x00A5',
    ]);
    expect(reference.markerByteHex, '0xA5');
    expect(reference.trailingBytesHex, 'DE AD');
    expect(reference.rawPayload, record.payload);
  });
}
