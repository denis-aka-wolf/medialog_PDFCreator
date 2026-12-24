import 'package:pdf/pdf.dart';

/// Converts a conventional 0xAARRGGBB integer to the PDF color model.
PdfColor pdfColorFromArgb(int argb) {
  final alpha = ((argb >> 24) & 0xFF) / 255;
  final red = ((argb >> 16) & 0xFF) / 255;
  final green = ((argb >> 8) & 0xFF) / 255;
  final blue = (argb & 0xFF) / 255;
  return PdfColor(red, green, blue, alpha);
}
