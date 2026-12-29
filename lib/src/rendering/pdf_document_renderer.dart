import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/diagnostic.dart';
import '../core/render_contract.dart';
import '../core/document_geometry.dart';
import 'pdf_color.dart';

/// Optional TrueType fonts for documents that need glyphs outside the
/// built-in PDF font encodings (for example, Windows-1251 Cyrillic).
class PdfFontSet {
  const PdfFontSet({
    required this.regular,
    this.bold,
    this.italic,
    this.boldItalic,
  });

  final Uint8List regular;
  final Uint8List? bold;
  final Uint8List? italic;
  final Uint8List? boldItalic;
}

/// PDF backend for the physical-coordinate document IR.
///
/// Coordinates are measured in PDF points from the page's top-left corner.
/// In strict mode, any unsupported or malformed visual element prevents the
/// output file from being written.
class PdfDocumentRenderer implements DocumentRenderer {
  PdfDocumentRenderer({
    required this.outputPath,
    this.fonts,
    this.strict = true,
  });

  final String outputPath;
  final PdfFontSet? fonts;

  /// Do not produce a misleading partial PDF when true.
  final bool strict;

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

    final fontSet = _loadFonts(diagnostics);
    if (strict && diagnostics.any((item) => item.severity == DiagnosticSeverity.fatal)) {
      return RenderResult(
        outputPath: outputPath,
        pageCount: 0,
        diagnostics: List.unmodifiable(diagnostics),
      );
    }

    final pdf = pw.Document();
    var invalidPageGeometry = false;

    for (var pageIndex = 0; pageIndex < document.pages.length; pageIndex++) {
      final page = document.pages[pageIndex];
      final pageWidth = page.size.width.value;
      final pageHeight = page.size.height.value;
      if (!_isPositiveFinite(pageWidth) || !_isPositiveFinite(pageHeight)) {
        invalidPageGeometry = true;
        diagnostics.add(Diagnostic(
          code: 'PDF_INVALID_PAGE_GEOMETRY',
          message: 'Page dimensions must be finite positive PDF points.',
          severity: DiagnosticSeverity.error,
          details: {'page': pageIndex + 1, 'width': pageWidth, 'height': pageHeight},
        ));
        continue;
      }

      final children = <pw.Widget>[];
      for (var elementIndex = 0;
          elementIndex < page.elements.length;
          elementIndex++) {
        final element = page.elements[elementIndex];
        final bounds = element.bounds;
        if (!_validBounds(bounds)) {
          diagnostics.add(Diagnostic(
            code: 'PDF_INVALID_ELEMENT_BOUNDS',
            message: 'Element bounds must be finite and have positive width and height.',
            severity: DiagnosticSeverity.error,
            details: {'page': pageIndex + 1, 'element': elementIndex + 1},
          ));
          continue;
        }
        if (element is RenderText &&
            (!_isPositiveFinite(element.fontSize) ||
                !_isFinite(element.lineSpacing) ||
                !_isFinite(element.letterSpacing))) {
          diagnostics.add(Diagnostic(
            code: 'PDF_INVALID_TEXT_STYLE',
            message: 'Text font size must be positive and all spacing values must be finite.',
            severity: DiagnosticSeverity.error,
            details: {'page': pageIndex + 1, 'element': elementIndex + 1},
          ));
          continue;
        }
        if (element is RenderText) {
          if (fontSet == null && _requiresUnicodeFont(element.text)) {
            diagnostics.add(Diagnostic(
              code: 'PDF_UNICODE_FONT_REQUIRED',
              message: 'Text contains glyphs outside the built-in WinAnsi font encoding; supply a TrueType font set.',
              severity: DiagnosticSeverity.error,
              details: {'page': pageIndex + 1, 'element': elementIndex + 1},
            ));
            continue;
          }
          if (fontSet != null && !_hasRequestedFontVariant(element, fontSet)) {
            diagnostics.add(Diagnostic(
              code: 'PDF_FONT_VARIANT_MISSING',
              message: 'The supplied TrueType font set does not contain the requested text style variant.',
              severity: DiagnosticSeverity.error,
              details: {'page': pageIndex + 1, 'element': elementIndex + 1},
            ));
            continue;
          }
        }

        try {
          final widget = _buildElement(element, fontSet);
          if (widget == null) {
            diagnostics.add(Diagnostic(
              code: 'PDF_UNSUPPORTED_ELEMENT',
              message: 'Unsupported render element: ${element.runtimeType}.',
              severity: DiagnosticSeverity.error,
              details: {'page': pageIndex + 1, 'element': elementIndex + 1},
            ));
          } else {
            children.add(widget);
          }
        } catch (error) {
          diagnostics.add(Diagnostic(
            code: 'PDF_ELEMENT_RENDER_FAILED',
            message: 'Could not render ${element.runtimeType}: $error',
            severity: DiagnosticSeverity.error,
            details: {'page': pageIndex + 1, 'element': elementIndex + 1},
          ));
        }
      }

      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat(pageWidth, pageHeight),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Stack(children: children),
      ));
    }

    if (invalidPageGeometry || (strict && diagnostics.any((item) =>
        item.severity == DiagnosticSeverity.error ||
        item.severity == DiagnosticSeverity.fatal))) {
      return RenderResult(
        outputPath: outputPath,
        pageCount: 0,
        diagnostics: List.unmodifiable(diagnostics),
      );
    }

    final Uint8List pdfBytes;
    try {
      pdfBytes = await pdf.save();
    } catch (error) {
      diagnostics.add(Diagnostic(
        code: 'PDF_SERIALIZATION_FAILED',
        message: 'Could not serialize the PDF document: $error',
        severity: DiagnosticSeverity.fatal,
      ));
      return RenderResult(
        outputPath: outputPath,
        pageCount: 0,
        diagnostics: List.unmodifiable(diagnostics),
      );
    }

    final output = File(outputPath);
    await output.parent.create(recursive: true);
    await output.writeAsBytes(pdfBytes, flush: true);

    return RenderResult(
      outputPath: output.absolute.path,
      pageCount: document.pages.length,
      diagnostics: List.unmodifiable(diagnostics),
    );
  }

  _LoadedFonts? _loadFonts(List<Diagnostic> diagnostics) {
    final source = fonts;
    if (source == null) return null;
    try {
      return _LoadedFonts(
        regular: pw.Font.ttf(ByteData.sublistView(source.regular)),
        bold: source.bold == null
            ? null
            : pw.Font.ttf(ByteData.sublistView(source.bold!)),
        italic: source.italic == null
            ? null
            : pw.Font.ttf(ByteData.sublistView(source.italic!)),
        boldItalic: source.boldItalic == null
            ? null
            : pw.Font.ttf(ByteData.sublistView(source.boldItalic!)),
      );
    } catch (error) {
      diagnostics.add(Diagnostic(
        code: 'PDF_FONT_LOAD_FAILED',
        message: 'Could not load the supplied TrueType font set: $error',
        severity: DiagnosticSeverity.fatal,
      ));
      return null;
    }
  }

  pw.Widget? _buildElement(RenderElement element, _LoadedFonts? fontSet) {
    final bounds = element.bounds;
    final left = bounds.left.value;
    final top = bounds.top.value;
    final width = bounds.width.value;
    final height = bounds.height.value;

    if (element is RenderText) {
      final alignment = switch (element.alignment) {
        RenderTextAlignment.left => pw.TextAlign.left,
        RenderTextAlignment.center => pw.TextAlign.center,
        RenderTextAlignment.right => pw.TextAlign.right,
      };
      final verticalAlignment = switch (element.verticalAlignment) {
        RenderTextVerticalAlignment.top => pw.Alignment.topLeft,
        RenderTextVerticalAlignment.center => pw.Alignment.centerLeft,
        RenderTextVerticalAlignment.bottom => pw.Alignment.bottomLeft,
      };
      final font = _selectFont(element, fontSet);
      final decorations = <pw.TextDecoration>[
        if (element.underline) pw.TextDecoration.underline,
        if (element.strikeThrough) pw.TextDecoration.lineThrough,
      ];
      return pw.Positioned(
        left: left,
        top: top,
        child: pw.SizedBox(
          width: width,
          height: height,
          child: pw.Container(
            alignment: verticalAlignment,
            color: element.backgroundColor == null
                ? null
                : pdfColorFromArgb(element.backgroundColor!),
            child: pw.Text(
              element.text,
              textAlign: alignment,
              style: pw.TextStyle(
                font: font,
                fontSize: element.fontSize,
                lineSpacing: element.lineSpacing,
                letterSpacing: element.letterSpacing,
                color: pdfColorFromArgb(element.color),
                decoration: decorations.isEmpty
                    ? null
                    : pw.TextDecoration.combine(decorations),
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

    if (element is RenderImage) {
      if (element.bytes.isEmpty) {
        throw const FormatException('Image byte array is empty.');
      }
      final fit = switch (element.fit) {
        RenderImageFit.contain => pw.BoxFit.contain,
        RenderImageFit.cover => pw.BoxFit.cover,
        RenderImageFit.fill => pw.BoxFit.fill,
      };
      return pw.Positioned(
        left: left,
        top: top,
        child: pw.SizedBox(
          width: width,
          height: height,
          child: pw.Image(
            pw.MemoryImage(element.bytes),
            fit: fit,
          ),
        ),
      );
    }

    return null;
  }

  bool _hasRequestedFontVariant(RenderText text, _LoadedFonts fontSet) {
    if (text.bold && text.italic) return fontSet.boldItalic != null;
    if (text.bold) return fontSet.bold != null;
    if (text.italic) return fontSet.italic != null;
    return true;
  }

  static const _winAnsiSupplementary = <int>{
    0x0192, 0x02C6, 0x02DC, 0x0152, 0x0153, 0x0160, 0x0161,
    0x0178, 0x017D, 0x017E, 0x20AC, 0x2013, 0x2014, 0x2018, 0x2019, 0x201A,
    0x201C, 0x201D, 0x201E, 0x2020, 0x2021, 0x2022, 0x2026,
    0x2030, 0x2039, 0x203A, 0x2122,
  };

  bool _requiresUnicodeFont(String text) => text.runes.any(
        (codePoint) =>
            codePoint > 0xFF && !_winAnsiSupplementary.contains(codePoint),
      );

  pw.Font _selectFont(RenderText text, _LoadedFonts? fontSet) {
    if (fontSet != null) {
      if (text.bold && text.italic && fontSet.boldItalic != null) {
        return fontSet.boldItalic!;
      }
      if (text.bold && fontSet.bold != null) return fontSet.bold!;
      if (text.italic && fontSet.italic != null) return fontSet.italic!;
      return fontSet.regular;
    }
    if (text.bold && text.italic) return pw.Font.helveticaBoldOblique();
    if (text.bold) return pw.Font.helveticaBold();
    if (text.italic) return pw.Font.helveticaOblique();
    return pw.Font.helvetica();
  }

  bool _validBounds(RectPoints bounds) =>
      _isFinite(bounds.left.value) &&
      _isFinite(bounds.top.value) &&
      _isPositiveFinite(bounds.width.value) &&
      _isPositiveFinite(bounds.height.value);

  bool _isPositiveFinite(double value) => _isFinite(value) && value > 0;

  bool _isFinite(double value) => value.isFinite;
}

class _LoadedFonts {
  const _LoadedFonts({
    required this.regular,
    this.bold,
    this.italic,
    this.boldItalic,
  });

  final pw.Font regular;
  final pw.Font? bold;
  final pw.Font? italic;
  final pw.Font? boldItalic;
}
