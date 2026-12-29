import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

    test('renders positioned raster images and extended text styles', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-image-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/image.pdf';
      // A valid 1x1 PNG. The test exercises the real PDF image embedding path.
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );

      final result = await PdfDocumentRenderer(outputPath: output).render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(300),
                height: PdfPoints(300),
              ),
              elements: [
                const RenderText(
                  bounds: RectPoints(
                    left: PdfPoints(10),
                    top: PdfPoints(10),
                    width: PdfPoints(200),
                    height: PdfPoints(40),
                  ),
                  text: 'Styled text',
                  bold: true,
                  italic: true,
                  underline: true,
                  strikeThrough: true,
                  verticalAlignment: RenderTextVerticalAlignment.center,
                  backgroundColor: 0xFFEFEFEF,
                ),
                RenderImage(
                  bounds: const RectPoints(
                    left: PdfPoints(20),
                    top: PdfPoints(80),
                    width: PdfPoints(120),
                    height: PdfPoints(120),
                  ),
                  bytes: png,
                  fit: RenderImageFit.contain,
                ),
              ],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isFalse);
      expect(result.pageCount, 1);
      expect(await File(output).exists(), isTrue);
      expect((await File(output).readAsBytes()).length, greaterThan(500));
    });


    test('requires an explicit TrueType font for Cyrillic text', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-cyrillic-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/cyrillic.pdf';

      final result = await PdfDocumentRenderer(outputPath: output).render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(200),
                height: PdfPoints(200),
              ),
              elements: const [
                RenderText(
                  bounds: RectPoints(
                    left: PdfPoints(10),
                    top: PdfPoints(10),
                    width: PdfPoints(180),
                    height: PdfPoints(30),
                  ),
                  text: 'Медиалог',
                ),
              ],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isTrue);
      expect(result.pageCount, 0);
      expect(result.diagnostics.single.code, 'PDF_UNICODE_FONT_REQUIRED');
      expect(await File(output).exists(), isFalse);
    });

    test('strict mode refuses to write a partial PDF for invalid bounds', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-strict-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/invalid.pdf';

      final result = await PdfDocumentRenderer(outputPath: output).render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(300),
                height: PdfPoints(300),
              ),
              elements: const [
                RenderText(
                  bounds: RectPoints(
                    left: PdfPoints(0),
                    top: PdfPoints(0),
                    width: PdfPoints(0),
                    height: PdfPoints(20),
                  ),
                  text: 'Invalid',
                ),
              ],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isTrue);
      expect(result.pageCount, 0);
      expect(result.diagnostics.single.code, 'PDF_INVALID_ELEMENT_BOUNDS');
      expect(await File(output).exists(), isFalse);
    });


    test('reports an invalid raster image and does not leave a partial PDF', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-bad-image-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/bad-image.pdf';

      final result = await PdfDocumentRenderer(outputPath: output).render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(200),
                height: PdfPoints(200),
              ),
              elements: [
                RenderImage(
                  bounds: const RectPoints(
                    left: PdfPoints(10),
                    top: PdfPoints(10),
                    width: PdfPoints(80),
                    height: PdfPoints(80),
                  ),
                  bytes: Uint8List.fromList([0, 1, 2, 3]),
                ),
              ],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isTrue);
      expect(result.pageCount, 0);
      expect(
        result.diagnostics.any((item) =>
            item.code == 'PDF_ELEMENT_RENDER_FAILED' ||
            item.code == 'PDF_SERIALIZATION_FAILED'),
        isTrue,
      );
      expect(await File(output).exists(), isFalse);
    });

    test('rejects invalid text metrics before PDF serialization', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-text-style-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/bad-text.pdf';

      final result = await PdfDocumentRenderer(outputPath: output).render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(200),
                height: PdfPoints(200),
              ),
              elements: const [
                RenderText(
                  bounds: RectPoints(
                    left: PdfPoints(10),
                    top: PdfPoints(10),
                    width: PdfPoints(80),
                    height: PdfPoints(30),
                  ),
                  text: 'Bad metrics',
                  fontSize: double.nan,
                ),
              ],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isTrue);
      expect(result.pageCount, 0);
      expect(result.diagnostics.single.code, 'PDF_INVALID_TEXT_STYLE');
      expect(await File(output).exists(), isFalse);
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

    test('rejects invalid page geometry without creating an output', () async {
      final directory = await Directory.systemTemp.createTemp('pdf-page-');
      addTearDown(() => directory.delete(recursive: true));
      final output = '${directory.path}/page.pdf';

      final result = await PdfDocumentRenderer(outputPath: output).render(
        RenderDocument(
          pages: [
            RenderPage(
              size: const PageSize(
                width: PdfPoints(double.infinity),
                height: PdfPoints(300),
              ),
              elements: const [],
            ),
          ],
        ),
      );

      expect(result.hasErrors, isTrue);
      expect(result.pageCount, 0);
      expect(result.diagnostics.single.code, 'PDF_INVALID_PAGE_GEOMETRY');
      expect(await File(output).exists(), isFalse);
    });
  });
}
