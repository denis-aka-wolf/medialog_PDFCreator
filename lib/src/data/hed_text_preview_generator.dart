import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../formats/hed_expression_catalog.dart';
import '../formats/hed_c041_expression_reference.dart';
import '../formats/hed_c042_text_record.dart';
import '../formats/hed_reader.dart';
import '../formats/hed_stream_inventory.dart';

/// Создаёт черновой текстовый PDF из подтверждённых текстовых записей HED.
///
/// Это не визуальный рендерер: координаты, шрифты, таблицы, положение
/// изображений, разрывы страниц и вычисляемые значения пока не восстанавливаются.
class HedTextPreviewGenerator {
  const HedTextPreviewGenerator();

  Future<int> generate({
    required List<int> bytes,
    required String outputPath,
    required int templateId,
  }) async {
    final stream = HedReader(bytes, sourceName: 'TEMPLATE:$templateId').read();
    final expressionCatalog = HedExpressionCatalog.fromStream(stream);
    final expressionByIndex = <int, String>{
      for (final entry in expressionCatalog.entries) entry.index: entry.expression,
    };
    final inventory = HedStreamInventory.fromStream(stream);
    final graphicResources = inventory.streams
        .expand((item) => item.graphicResources)
        .toList(growable: false);
    final previewableGraphics = graphicResources
        .where((item) => item.pngBytes != null)
        .toList(growable: false);
    final content = <pw.Widget>[];
    var textRecordCount = 0;
    var expressionCount = 0;
    var externalTextCount = 0;
    final referenceDiagnostics = <String>[];

    for (final record in stream.records) {
      if (record.id == HedC042TextRecord.recordId) {
        final textRecord = HedC042TextRecord.fromRecord(
          record,
          sourceName: stream.sourceName,
        );
        final text = decodeWindows1251(textRecord.textBytes)
            .replaceAll('\u0000', '')
            .trim();
        if (text.isEmpty) continue;
        textRecordCount++;
        content.add(pw.Text(
          text,
          style: const pw.TextStyle(fontSize: 10, lineSpacing: 1.15),
        ));
        content.add(pw.SizedBox(height: 4));
      } else if (record.id == HedC041ExpressionReference.recordId) {
        final reference = HedC041ExpressionReference.fromRecord(
          record,
          sourceName: stream.sourceName,
        );
        final index = reference.index;
        final expression = expressionByIndex[index];
        expressionCount++;
        referenceDiagnostics.add(
          'C041 index=$index; parameters=${reference.numericParametersHex.join(', ')}; '
          'marker=${reference.markerByteHex}; '
          'trailing=[${reference.trailingBytesHex}]',
        );
        content.add(pw.Text(
          expression == null
              ? '[Вычисляемое поле: C041 / индекс $index / определение C03F не найдено]'
              : '[Вычисляемое поле: C041 / индекс $index] $expression',
          style: pw.TextStyle(
            fontSize: 9,
            color: PdfColors.blueGrey700,
            fontStyle: pw.FontStyle.italic,
          ),
        ));
      }
    }

    for (final record in stream.records.where((item) => item.id == 0xC05B)) {
      final external = record.externalData;
      if (external == null) continue;
      final terminator = external.indexOf(0);
      final textBytes = terminator < 0
          ? external
          : external.sublist(0, terminator);
      if (textBytes.isEmpty || !_looksLikeWindows1251Text(textBytes)) continue;
      final text = decodeWindows1251(textBytes).trim();
      if (text.isEmpty) continue;
      externalTextCount++;
      content.add(pw.SizedBox(height: 12));
      content.add(pw.Text(
        'Внешний текстовый ресурс C05B · смещение 0x${record.offset.toRadixString(16)}',
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
      ));
      content.add(pw.SizedBox(height: 4));
      content.add(pw.Text(
        text,
        style: const pw.TextStyle(fontSize: 9, lineSpacing: 1.1),
      ));
    }

    for (final resource in graphicResources.where((item) => item.pngBytes == null)) {
      final dimensions = resource.width == null || resource.height == null
          ? ''
          : ' · ${resource.width} × ${resource.height} px';
      content.add(pw.SizedBox(height: 8));
      content.add(pw.Text(
        'Ресурс 0x${resource.recordId.toRadixString(16).toUpperCase()} · '
        '${resource.format ?? 'неизвестный тип'} · '
        '${resource.chunkCount} сегм. · ${resource.payload.length} байт'
        '$dimensions',
        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
      ));
      content.add(pw.Text(
        resource.decodeError ??
            'Ресурс сохранён без потерь, но декодер этого типа пока не реализован.',
        style: const pw.TextStyle(fontSize: 8),
      ));
    }

    if (textRecordCount == 0 && expressionCount == 0 && externalTextCount == 0 && graphicResources.isEmpty) {
      throw const FormatException(
        'В HED не найдены текстовые записи C042 или ссылки на поля C041.',
      );
    }

    final fontFile = File(r'C:\Windows\Fonts\arial.ttf');
    if (!await fontFile.exists()) {
      throw const FileSystemException(
        'Для чернового HED-просмотра нужен шрифт Arial: C:\\Windows\\Fonts\\arial.ttf',
      );
    }
    final font = pw.Font.ttf(ByteData.sublistView(await fontFile.readAsBytes()));
    final pdf = pw.Document();
    pdf.addPage(pw.MultiPage(
      maxPages: 200,
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(48, 48, 48, 48),
      theme: pw.ThemeData.withFont(base: font, bold: font, italic: font),
      header: (_) => pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 16),
        child: pw.Text(
          'Черновой текстовый просмотр HED · TEMPLATE_ID=$templateId',
          style: pw.TextStyle(fontSize: 8, color: PdfColors.blueGrey700),
        ),
      ),
      build: (_) => [
        pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 18),
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.orange),
            color: PdfColors.orange50,
          ),
          child: pw.Text(
            'Это не точная копия макета. Текст извлечён из C042 и печатных блоков C05B, ссылки C041 показаны маркерами. '
            'Геометрия, форматирование, размещение изображений, таблицы, колонтитулы и значения полей ещё не восстановлены. Некоторые C050 изображения выводятся отдельным приложением ниже.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        ...content,
        pw.NewPage(),
        pw.Text(
          'Структурный отчёт HED',
          style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 5),
        pw.Text(
          'Обнаружено потоков: ${inventory.streams.length}; '
          'записей во всех потоках: ${inventory.totalRecordCount}; '
          'графических ресурсов: ${inventory.totalGraphicResourceCount}. '
          'Вложенные потоки C04B/C04D анализируются отдельно. '
          'Отчёт не приписывает неизвестным полям неподтверждённую семантику.',
          style: const pw.TextStyle(fontSize: 8),
        ),
        pw.SizedBox(height: 12),
        for (final item in inventory.streams) ...[
          pw.Text(
            item.parentWrapper == null
                ? 'Основной поток: ${item.sourceName}'
                : 'Вложенный поток: ${item.parentWrapper}',
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            '${item.byteLength} байт · ${item.recordCount} записей · '
            '${item.zeroRegionLengths.length} нулевых областей '
            '(${item.zeroRegionLengths.join(', ')} байт)',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 5),
          if (item.c001Headers.isNotEmpty)
            pw.Text(
              'C001 leading DWORD values: ${item.c001Headers.map((header) => '0x${header.leadingDword.toRadixString(16).padLeft(8, '0').toUpperCase()}').join(', ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.c013FontResources.isNotEmpty)
            pw.Text(
              'C013 resources: ${item.c013FontResources.map((resource) => 'index=${resource.index}; WORD=[${resource.parameters.map((value) => '0x${value.toRadixString(16).padLeft(4, '0')}').join('/')}]; marker=0x${resource.marker.toRadixString(16).padLeft(2, '0')}; bytes=40; ASCII=[${resource.printableAsciiRuns.join('|')}]').join(' ; ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.c01cControlRecords.isNotEmpty)
            pw.Text(
              'C01C control records: ${item.c01cControlRecords.length}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          for (final block in item.c05cResourceBlocks) ...[
            pw.Text(
              'C05C resource catalog: ${block.c013EntryCount} entries; opaque tail ${block.opaqueTail.length} bytes',
              style: const pw.TextStyle(fontSize: 7),
            ),
            for (final resource in block.entries)
              pw.Text(
                '  embedded C013 index=${resource.index}; WORD=[${resource.numericParameters.map((value) => '0x${value.toRadixString(16).padLeft(4, '0')}').join('/')}]; marker=0x${resource.markerByte.toRadixString(16).padLeft(2, '0')}',
                style: const pw.TextStyle(fontSize: 6),
              ),
          ],
          for (final diagnostic in item.c05cDiagnostics)
            pw.Text(
              'C05C diagnostic: $diagnostic',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.externalDataBlocks.isNotEmpty)
            pw.Text(
              'Length-prefixed external blocks: ${item.externalDataBlocks.map((block) => '0x${block.recordId.toRadixString(16).toUpperCase()} @0x${block.recordOffset.toRadixString(16)} → ${block.length} bytes at 0x${block.dataOffset.toRadixString(16)}').join(' ; ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          for (final entry in item.recordCounts.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key)))
            pw.Text(
              '0x${entry.key.toRadixString(16).padLeft(4, '0').toUpperCase()}: ${entry.value}',
              style: const pw.TextStyle(fontSize: 8),
            ),
          pw.SizedBox(height: 5),
          if (item.c019Records.isNotEmpty)
            pw.Text(
              'C019: ${item.c019Records.map((record) => 'tag=0x${record.variantTag.toRadixString(16).toUpperCase()} words=[${record.words.map((word) => word.toRadixString(16).padLeft(4, '0').toUpperCase()).join(' ')}]').join('; ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.c040Records.isNotEmpty)
            pw.Text(
              'C040: ${item.c040Records.map((record) => record.words.map((word) => word.toRadixString(16).padLeft(4, '0').toUpperCase()).join(' ')).join(' | ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.c041References.isNotEmpty)
            pw.Text(
              'C041: ${item.c041References.map((record) => 'index=${record.index}; ${record.numericParametersHex.join('/')} ; marker=${record.markerByteHex}; tail=[${record.trailingBytesHex}]').join(' | ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.c042Records.isNotEmpty)
            pw.Text(
              'C042 codes: ${item.c042Records.map((record) => '0x${record.rawCode.toRadixString(16).padLeft(4, '0')}→0x${record.handlerAdjustedCode.toRadixString(16).padLeft(4, '0')}').join(', ')}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.parentWrapper != null)
            for (final record in item.c042Records) ...[
              pw.Text(
                'C042 text: ${decodeWindows1251(record.textBytes).replaceAll('\u0000', '').trim()}',
                style: const pw.TextStyle(fontSize: 8),
              ),
              pw.SizedBox(height: 3),
            ],
          pw.Text(
            'C03E: ${item.c03eDefinitionCount}; C03F: ${item.c03fExpressionCount}; '
            'C05B references: ${item.externalTextReferences.length}; '
            'unresolved C041: ${item.unresolvedC041Indices.isEmpty ? 'нет' : item.unresolvedC041Indices.join(', ')}; '
            'unreferenced C03E: ${item.unreferencedC03eIndices.isEmpty ? 'нет' : item.unreferencedC03eIndices.join(', ')}',
            style: const pw.TextStyle(fontSize: 7),
          ),
          for (final diagnostic in item.externalTextDiagnostics)
            pw.Text(
              'C05B diagnostic: $diagnostic',
              style: const pw.TextStyle(fontSize: 7),
            ),
          for (final resource in item.graphicResources)
            pw.Text(
              'Graphic 0x${resource.recordId.toRadixString(16).toUpperCase()} @0x${resource.firstOffset.toRadixString(16)}: '
              '${resource.width ?? '?'}×${resource.height ?? '?'}; '
              '${resource.chunkCount} chunks; ${resource.payload.length} bytes; '
              '${resource.hasPreview ? 'decoded' : resource.decodeError ?? 'opaque'}',
              style: const pw.TextStyle(fontSize: 7),
            ),
          if (item.textFlow.fragments.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              'C042 ordered text-flow context: ${item.textFlow.fragments.length} fragments',
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            ),
            for (final fragment in item.textFlow.fragments) ...[
              pw.Text(
                'C042 @0x${fragment.sourceOffset.toRadixString(16)}; '
                'raw=0x${fragment.textRecord.rawCode.toRadixString(16).padLeft(4, '0')}; '
                'adjusted=0x${fragment.textRecord.handlerAdjustedCode.toRadixString(16).padLeft(4, '0')}; '
                'C040=[${fragment.nearestPrecedingC040?.words.map((word) => word.toRadixString(16).padLeft(4, '0')).join(' ') ?? 'none'}]; '
                'C041=${fragment.nearestPrecedingC041?.index ?? 'none'}; '
                'C019=${fragment.nearestPrecedingC019?.variantTag ?? 'none'}; '
                'C01C=${fragment.nearestPrecedingC01C == null ? 'none' : 'present'}; '
                'zero spans=${fragment.interveningZeroRegionLengths.join(',')}',
                style: const pw.TextStyle(fontSize: 6),
              ),
              if (fragment.textRecord.textBytes.isNotEmpty)
                pw.Text(
                  decodeWindows1251(fragment.textRecord.textBytes)
                      .replaceAll('\u0000', '')
                      .trim(),
                  style: const pw.TextStyle(fontSize: 7),
                ),
              pw.SizedBox(height: 3),
            ],
          ],
          pw.SizedBox(height: 12),
        ],
        if (referenceDiagnostics.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.NewPage(),
          pw.Text(
            'Структурный инвентарь ссылок C041',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            'Пять WORD-параметров и BYTE-маркер приведены в исходном порядке. '
            'Их назначение пока не установлено; значения показаны только для дальнейшего анализа.',
            style: const pw.TextStyle(fontSize: 8),
          ),
          pw.SizedBox(height: 8),
          for (final diagnostic in referenceDiagnostics) ...[
            pw.Text(
              diagnostic,
              style: const pw.TextStyle(fontSize: 8),
            ),
            pw.SizedBox(height: 4),
          ],
        ],
        if (previewableGraphics.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.Text(
            'Извлечённые графические ресурсы C050',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          for (var index = 0; index < previewableGraphics.length; index++) ...[
            pw.Text(
              'Ресурс ${index + 1}: ${previewableGraphics[index].width} × ${previewableGraphics[index].height} px '
              '(${previewableGraphics[index].chunkCount} сегм.)',
              style: const pw.TextStyle(fontSize: 8),
            ),
            pw.SizedBox(height: 4),
            pw.Image(
              pw.MemoryImage(previewableGraphics[index].pngBytes!),
              fit: pw.BoxFit.contain,
              height: 360,
            ),
            pw.SizedBox(height: 16),
          ],
        ],
      ],
    ));

    final file = File(outputPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(await pdf.save(), flush: true);
    return textRecordCount;
  }

  static bool _looksLikeWindows1251Text(List<int> bytes) {
    var printable = 0;
    for (final byte in bytes) {
      if (byte == 9 || byte == 10 || byte == 13 || byte >= 0x20) {
        printable++;
      }
    }
    return printable / bytes.length >= 0.95;
  }

  /// Декодирует однобайтовый текст Windows-1251 без потери кириллицы.
  static String decodeWindows1251(List<int> bytes) {
    const upperMap = <int>[
      0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021,
      0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
      0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
      0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
      0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
      0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
      0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
      0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
    ];
    final output = <int>[];
    for (final raw in bytes) {
      final value = raw & 0xFF;
      if (value < 0x80) {
        output.add(value);
      } else if (value < 0xC0) {
        output.add(upperMap[value - 0x80]);
      } else if (value < 0xE0) {
        output.add(0x0410 + value - 0xC0);
      } else {
        output.add(0x0430 + value - 0xE0);
      }
    }
    return String.fromCharCodes(output);
  }
}
