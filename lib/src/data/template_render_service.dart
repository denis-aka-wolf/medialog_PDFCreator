import 'dart:convert';
import 'dart:io';

import '../core/diagnostic.dart';
import '../core/document_source.dart';
import '../core/render_contract.dart';
import 'high_edit_activex_bridge.dart';
import 'medialog_install_config.dart';
import 'rtf_pdf_converter.dart';
import 'template_source_loader.dart';

class TemplateRenderService {
  const TemplateRenderService({
    this.configDirectory,
    this.medialogDirectory,
    this.baseFilesDirectory,
    this.dbAccessFile,
    this.connectionServer,
    this.connectionDatabase,
    this.connectionUser,
    this.connectionPassword,
    this.integratedSecurity,
    this.templateLoader = const TemplateSourceLoader(),
    this.rtfConverter = const RtfPdfConverter(),
  });

  final String? configDirectory;
  final String? medialogDirectory;
  final String? baseFilesDirectory;
  final String? dbAccessFile;
  final String? connectionServer;
  final String? connectionDatabase;
  final String? connectionUser;
  final String? connectionPassword;
  final bool? integratedSecurity;
  final TemplateSourceLoader templateLoader;
  final RtfPdfConverter rtfConverter;

  Future<RenderResult> render({
    required DocumentSourceRef source,
    required String outputPath,
  }) async {
    if (outputPath.trim().isEmpty || !outputPath.toLowerCase().endsWith('.pdf')) {
      throw const TemplateRenderException(
        'The output path must be a non-empty .pdf file path.',
      );
    }
    if (source.type != DocumentSourceType.template) {
      throw const TemplateRenderException(
        'Only TEMPLATE sources are currently supported.',
      );
    }
    final config = await MedialogInstallConfig.discover(
      explicitDirectory: configDirectory,
      explicitMedialogDirectory: medialogDirectory,
      explicitBaseFilesDirectory: baseFilesDirectory,
      explicitDbAccessFile: dbAccessFile,
      overrideServer: connectionServer,
      overrideDatabase: connectionDatabase,
      overrideUser: connectionUser,
      overridePassword: connectionPassword,
      overrideIntegratedSecurity: integratedSecurity,
    );
    final template = await templateLoader.load(
      templateId: source.id,
      config: config,
    );
    if (template.tableName.isNotEmpty ||
        (template.localRequestId ?? 0) > 0 ||
        (template.folderTypeId ?? 0) > 0) {
      throw const TemplateRenderException(
        'This template requires a record/data context (TABLENAME, LOC_REQ_ID '
        'or MOTCONSU_FLDR_TYPES_ID). TEMPLATE_ID alone is insufficient.',
      );
    }
    final extension = template.filePath.toLowerCase();
    final isHed = extension.endsWith('.hed');
    if ((template.headFootId ?? 0) > 0 && !isHed) {
      throw const TemplateRenderException(
        'This template references a separate header/footer resource '
        '(HeadFoot_ID), which is not yet rendered.',
      );
    }
    if (isHed) {
      if ((template.headFootId ?? 0) > 0) {
        throw TemplateRenderException(
          'Шаблон TEMPLATE_ID=${source.id} использует отдельный ресурс '
          'HEAD/FOOT (HeadFoot_ID=${template.headFootId}). Его загрузка '
          'через вспомогательные экземпляры HighEdit ещё не реализована. '
          'PDF не создан, чтобы не выдавать документ без колонтитулов за полный.',
        );
      }
      final temporaryPath =
          '$outputPath.${DateTime.now().microsecondsSinceEpoch}.tmp.pdf';
      final temporaryFile = File(temporaryPath);
      try {
        await const HighEditActiveXBridge().render(
          sourcePath: template.filePath,
          outputPath: temporaryPath,
          medialogDirectory: config.medialogDirectory,
          baseFilesDirectory: config.baseFilesDirectory,
          printMode: template.printMode ?? 0,
        );
        final pdfBytes = await temporaryFile.readAsBytes();
        _validatePdf(pdfBytes);
        await temporaryFile.copy(outputPath);
        return RenderResult(
          outputPath: File(outputPath).absolute.path,
          pageCount: _countPages(pdfBytes),
          diagnostics: const [
            Diagnostic(
              code: 'HED_HIGH_EDIT_NATIVE',
              message: 'HED обработан штатным HighEdit ActiveX в отдельном 32-разрядном процессе. Вычисляемые поля Medialog и отдельные HEAD/FOOT пока не поддерживаются.',
              severity: DiagnosticSeverity.warning,
            ),
          ],
        );
      } finally {
        if (await temporaryFile.exists()) {
          await temporaryFile.delete();
        }
      }
    }
    if (!extension.endsWith('.rtf')) {
      throw TemplateRenderException(
        'Unsupported template extension: ${template.filePath}',
      );
    }

    final bytes = await File(template.filePath).readAsBytes();
    final sourceText = latin1.decode(bytes, allowInvalid: true);
    if (sourceText.contains('##Field##::')) {
      throw const TemplateRenderException(
        'The RTF template contains dynamic ##Field## workers. The template '
        'and its database record were loaded, but field evaluation is not '
        'implemented yet. No PDF was created with unresolved placeholders.',
      );
    }

    final temporaryPath =
        '$outputPath.${DateTime.now().microsecondsSinceEpoch}.tmp.pdf';
    final temporaryFile = File(temporaryPath);
    try {
      await rtfConverter.convert(
        inputPath: template.filePath,
        outputPath: temporaryPath,
      );
      final pdfBytes = await temporaryFile.readAsBytes();
      _validatePdf(pdfBytes);

      await temporaryFile.copy(outputPath);
      final outputFile = File(outputPath);
      return RenderResult(
        outputPath: outputFile.absolute.path,
        pageCount: _countPages(pdfBytes),
        diagnostics: const [],
      );
    } finally {
      if (await temporaryFile.exists()) {
        await temporaryFile.delete();
      }
    }
  }
}

class TemplateRenderException implements Exception {
  const TemplateRenderException(this.message);
  final String message;

  @override
  String toString() => message;
}

void _validatePdf(List<int> bytes) {
  if (bytes.length < 5 || String.fromCharCodes(bytes.take(5)) != '%PDF-') {
    throw const TemplateRenderException('PDF validation failed after conversion.');
  }
}

int _countPages(List<int> bytes) {
  final source = latin1.decode(bytes, allowInvalid: true);
  final pageTree = RegExp(
    r'/Type\s*/Pages\b[\s\S]{0,1024}?/Count\s+(\d+)',
  ).firstMatch(source);
  if (pageTree != null) return int.parse(pageTree.group(1)!);
  return RegExp(r'/Type\s*/Page\b').allMatches(source).length;
}
