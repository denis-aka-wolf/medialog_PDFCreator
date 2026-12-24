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
    this.alignment = RenderTextAlignment.left,
  }) : super(bounds);

  final String text;
  final double fontSize;
  /// ARGB color.
  final int color;
  final bool bold;
  final RenderTextAlignment alignment;
}

enum RenderTextAlignment { left, center, right }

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
