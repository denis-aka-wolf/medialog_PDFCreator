import 'dart:typed_data';

import 'diagnostic.dart';
import 'document_geometry.dart';

/// The renderer must preserve explicit page geometry and must not silently
/// substitute fonts, omit unsupported objects, or invent pagination rules.
abstract interface class DocumentRenderer {
  Future<RenderResult> render(RenderDocument document);
}

class RenderDocument {
  const RenderDocument({required this.pages, this.metadata = const {}});

  final List<RenderPage> pages;
  final Map<String, Object?> metadata;
}

class RenderPage {
  const RenderPage({required this.size, required this.elements});

  final PageSize size;
  final List<RenderElement> elements;
}

abstract class RenderElement {
  const RenderElement(this.bounds);
  final RectPoints bounds;
}

/// Text positioned in the document's top-left coordinate system.
class RenderText extends RenderElement {
  const RenderText({
    required RectPoints bounds,
    required this.text,
    this.fontSize = 10,
    this.color = 0xFF000000,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strikeThrough = false,
    this.alignment = RenderTextAlignment.left,
    this.verticalAlignment = RenderTextVerticalAlignment.top,
    this.lineSpacing = 1,
    this.letterSpacing = 0,
    this.backgroundColor,
  }) : super(bounds);

  final String text;
  final double fontSize;

  /// ARGB color.
  final int color;

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikeThrough;
  final RenderTextAlignment alignment;
  final RenderTextVerticalAlignment verticalAlignment;

  /// Multiplier applied to the font's natural line height.
  final double lineSpacing;

  /// Additional spacing between glyphs, in PDF points.
  final double letterSpacing;

  /// Optional ARGB background, clipped to [bounds].
  final int? backgroundColor;
}

enum RenderTextAlignment { left, center, right }

enum RenderTextVerticalAlignment { top, center, bottom }

/// Filled and/or outlined rectangle.
class RenderRectangle extends RenderElement {
  const RenderRectangle({
    required RectPoints bounds,
    this.fillColor,
    this.borderColor,
    this.borderWidth = 0,
  }) : super(bounds);

  /// ARGB color. Null means transparent.
  final int? fillColor;

  /// ARGB color. Null means no border.
  final int? borderColor;

  final double borderWidth;
}

/// A raster image whose source bytes are retained by the IR.
///
/// The adapter that creates this element is responsible for decoding the
/// source format or supplying an image format supported by the PDF backend.
class RenderImage extends RenderElement {
  const RenderImage({
    required RectPoints bounds,
    required this.bytes,
    this.fit = RenderImageFit.contain,
  }) : super(bounds);

  final Uint8List bytes;
  final RenderImageFit fit;
}

enum RenderImageFit { contain, cover, fill }

class RenderResult {
  const RenderResult({
    required this.outputPath,
    required this.pageCount,
    required this.diagnostics,
  });

  final String outputPath;
  final int pageCount;
  final List<Diagnostic> diagnostics;

  bool get hasErrors => diagnostics.any((d) =>
      d.severity == DiagnosticSeverity.error ||
      d.severity == DiagnosticSeverity.fatal);
}
