import 'dart:io';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/diagnostic.dart';
import '../core/render_contract.dart';
import 'pdf_color.dart';

/// First concrete PDF backend.
///
/// Coordinates in the IR are measured from the top-left in PDF points.
/// Unsupported visual elements are reported as errors rather than silently
/// being treated as successfully rendered.
class PdfDocumentRenderer implements DocumentRenderer {
  PdfDocumentRenderer({required this.outputPath});

  final String outputPath;

  @override
  Future<RenderResult> render(RenderDocument document) async {
    final diagnostics = <Diagnostic>[];

    if (document.pages.isEmpty) {
      return RenderResult(
        outputPath: outputPath,
        pageCount: 0,
        diagnostics: const [
          Diagnostic(
            code: 'PDF_EMPTY_DOCUMENT',
            message: 'A document must contain at least one page.',
            severity: DiagnosticSeverity.fatal,
          ),
        ],
      );
    }

    final pdf = pw.Document();
    for (var pageIndex = 0; pageIndex < document.pages.length; pageIndex++) {
      final page = document.pages[pageIndex];
      final children = <pw.Widget>[];

      for (var elementIndex = 0;
          elementIndex < page.elements.length;
          elementIndex++) {
        final element = page.elements[elementIndex];
        final widget = _buildElement(element);
        if (widget == null) {
          diagnostics.add(Diagnostic(
            code: 'PDF_UNSUPPORTED_ELEMENT',
            message: 'Unsupported render element: ${element.runtimeType}.',
            severity: DiagnosticSeverity.error,
            details: {
              'page': pageIndex + 1,
              'element': elementIndex + 1,
            },
          ));
        } else {
          children.add(widget);
        }
      }

      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat(
          page.size.width.value,
          page.size.height.value,
        ),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Stack(children: children),
      ));
    }

    final output = File(outputPath);
    await output.parent.create(recursive: true);
    await output.writeAsBytes(await pdf.save(), flush: true);

    return RenderResult(
      outputPath: output.absolute.path,
      pageCount: document.pages.length,
      diagnostics: diagnostics,
    );
  }

  pw.Widget? _buildElement(RenderElement element) {
    final bounds = element.bounds;
    final left = bounds.left.value;
    final top = bounds.top.value;
    final width = bounds.width.value;
    final height = bounds.height.value;

    if (element is RenderText) {
      final font = element.bold ? pw.Font.helveticaBold() : pw.Font.helvetica();
      final alignment = switch (element.alignment) {
        RenderTextAlignment.left => pw.TextAlign.left,
        RenderTextAlignment.center => pw.TextAlign.center,
        RenderTextAlignment.right => pw.TextAlign.right,
      };
      return pw.Positioned(
        left: left,
        top: top,
        child: pw.SizedBox(
          width: width,
          height: height,
          child: pw.Container(
            alignment: pw.Alignment.topLeft,
            child: pw.Text(
              element.text,
              textAlign: alignment,
              style: pw.TextStyle(
                font: font,
                fontSize: element.fontSize,
                color: pdfColorFromArgb(element.color),
              ),
            ),
          ),
        ),
      );
    }

    if (element is RenderRectangle) {
      final border = element.borderColor == null || element.borderWidth <= 0
          ? null
          : pw.Border.all(
              color: pdfColorFromArgb(element.borderColor!),
              width: element.borderWidth,
            );
      return pw.Positioned(
        left: left,
        top: top,
        child: pw.SizedBox(
          width: width,
          height: height,
          child: pw.Container(
            decoration: pw.BoxDecoration(
              color: element.fillColor == null
                  ? null
                  : pdfColorFromArgb(element.fillColor!),
              border: border,
            ),
          ),
        ),
      );
    }

    return null;
  }
}
