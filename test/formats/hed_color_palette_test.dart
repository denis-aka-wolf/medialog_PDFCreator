import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_color_palette.dart';
import 'package:test/test.dart';

void main() {
  test('decodes the 16 C025 entries as Windows COLORREF values', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final record = stream.records.singleWhere((item) => item.id == 0xC025);
    final palette = HedColorPalette.fromRecord(record, sourceName: 'T7593.HED');

    expect(palette.colors, hasLength(16));
    expect(palette.colors.map((color) => color.value), [
      0x00000000,
      0x00FF0000,
      0x00FFFF00,
      0x0000FF00,
      0x00FF00FF,
      0x000000FF,
      0x0000FFFF,
      0x00FFFFFF,
      0x007F007F,
      0x007F7F00,
      0x00007F00,
      0x007F007F,
      0x0000007F,
      0x00007F7F,
      0x007F7F7F,
      0x00C0C0C0,
    ]);

    expect(palette.colors[5].red, 0xFF);
    expect(palette.colors[5].green, 0);
    expect(palette.colors[5].blue, 0);
    expect(palette.rawPayload, record.payload);
  });
}
