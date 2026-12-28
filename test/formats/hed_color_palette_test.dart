import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_color_palette.dart';
import 'package:test/test.dart';

const expectedColors = [
  0x00000000,
  0x00FF0000,
  0x00FFFF00,
  0x0000FF00,
  0x00FF00FF,
  0x000000FF,
  0x0000FFFF,
  0x00FFFFFF,
  0x007F0000,
  0x007F7F00,
  0x00007F00,
  0x007F007F,
  0x0000007F,
  0x00007F7F,
  0x007F7F7F,
  0x00C0C0C0,
];

HedColorPalette _readPalette(String fileName) {
  final bytes = File('docs/$fileName').readAsBytesSync();
  final stream = HedReader(bytes, sourceName: fileName).read();
  final record = stream.records.singleWhere((item) => item.id == 0xC025);
  return HedColorPalette.fromRecord(record, sourceName: fileName);
}

void main() {
  test('декодирует 16 значений C025 как Windows COLORREF в T7593', () {
    final palette = _readPalette('T7593.HED');

    expect(palette.colors, hasLength(16));
    expect(palette.colors.map((color) => color.value), expectedColors);
    expect(palette.colors[5].red, 0xFF);
    expect(palette.colors[5].green, 0);
    expect(palette.colors[5].blue, 0);
    expect(palette.rawPayload, hasLength(66));
  });

  test('HEAD79 и FOOT79 содержат ту же последовательность C025', () {
    final head = _readPalette('HEAD79.HED');
    final foot = _readPalette('FOOT79.HED');

    expect(head.colors.map((color) => color.value), expectedColors);
    expect(foot.colors.map((color) => color.value), expectedColors);
    expect(head.rawPayload, orderedEquals(foot.rawPayload));
  });
}
