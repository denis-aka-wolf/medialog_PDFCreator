import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';
import 'package:test/test.dart';

void main() {
  group('PdfPoints', () {
    test('converts points to physical units without rounding', () {
      const value = PdfPoints(72);
      expect(value.inches, 1);
      expect(value.millimetres, closeTo(25.4, 1e-12));
    });
  });

  group('document geometry', () {
    test('keeps explicit page size and margins', () {
      const page = PageSize(
        width: PdfPoints(595.2756),
        height: PdfPoints(841.8898),
      );
      const margins = PageMargins(
        top: PdfPoints(36),
        right: PdfPoints(36),
        bottom: PdfPoints(36),
        left: PdfPoints(36),
      );

      expect(page.width.value, 595.2756);
      expect(page.height.value, 841.8898);
      expect(margins.left.value, 36);
      expect(margins.bottom.value, 36);
    });

    test('preserves fractional element coordinates', () {
      const bounds = RectPoints(
        left: PdfPoints(10.125),
        top: PdfPoints(20.25),
        width: PdfPoints(100.5),
        height: PdfPoints(12.75),
      );

      expect(bounds.left.value, 10.125);
      expect(bounds.top.value, 20.25);
      expect(bounds.width.value, 100.5);
      expect(bounds.height.value, 12.75);
    });
  });
}
