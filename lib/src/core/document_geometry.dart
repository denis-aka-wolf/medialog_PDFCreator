/// Canonical physical units used by the document model.
/// 1 point = 1/72 inch. Coordinates are measured from the page's top-left.
extension type const PdfPoints(double value) {
  double get inches => value / 72.0;
  double get millimetres => value * 25.4 / 72.0;
}

class PageSize {
  const PageSize({required this.width, required this.height});

  final PdfPoints width;
  final PdfPoints height;
}

class PageMargins {
  const PageMargins({
    required this.top,
    required this.right,
    required this.bottom,
    required this.left,
  });

  final PdfPoints top;
  final PdfPoints right;
  final PdfPoints bottom;
  final PdfPoints left;
}

class RectPoints {
  const RectPoints({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final PdfPoints left;
  final PdfPoints top;
  final PdfPoints width;
  final PdfPoints height;
}
