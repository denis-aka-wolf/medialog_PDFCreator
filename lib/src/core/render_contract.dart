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
