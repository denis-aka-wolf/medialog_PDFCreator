import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  group('PdfDocumentRenderer', () {
    test('writes a real PDF with explicit page geometry and text', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-renderer-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/document.pdf';

      final renderer = PdfDocumentRenderer(outputPath: output);
      final result = await renderer.render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(595.2756),
                height: PdfPoints(841.8898),
              ),
              elements: const [
                RenderText(
                  bounds: RectPoints(
                    left: PdfPoints(40),
                    top: PdfPoints(40),
                    width: PdfPoints(300),
                    height: PdfPoints(30),
                  ),
                  text: 'PDF renderer smoke test',
                  fontSize: 14,
                ),
                RenderRectangle(
                  bounds: RectPoints(
                    left: PdfPoints(40),
                    top: PdfPoints(90),
                    width: PdfPoints(200),
                    height: PdfPoints(60),
                  ),
                  fillColor: 0xFFE8EEF7,
                  borderColor: 0xFF3767A5,
                  borderWidth: 1,
                ),
              ],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isFalse);
      expect(result.pageCount, 1);
      expect(await File(output).exists(), isTrue);
      final bytes = await File(output).readAsBytes();
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(500));
    });

    test('does not claim an empty document was rendered', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-empty-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/empty.pdf';

      final result = await PdfDocumentRenderer(outputPath: output).render(
        const RenderDocument(pages: []),
      );

      expect(result.hasErrors, isTrue);
      expect(result.pageCount, 0);
      expect(await File(output).exists(), isFalse);
    });
  });
}
