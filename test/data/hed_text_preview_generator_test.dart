import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  test('decodes Windows-1251 Cyrillic text', () {
    expect(
      HedTextPreviewGenerator.decodeWindows1251(
        [0xC8, 0xD1, 0xCF, 0xCE, 0xCB, 0xCD, 0xC8, 0xD2, 0xC5, 0xCB, 0xDC],
      ),
      'ИСПОЛНИТЕЛЬ',
    );
  });

  test('decodes special Windows-1251 punctuation and Ё', () {
    expect(
      HedTextPreviewGenerator.decodeWindows1251([0xA8, 0x20, 0x97, 0x20, 0xB8]),
      'Ё — ё',
    );
  });
}
