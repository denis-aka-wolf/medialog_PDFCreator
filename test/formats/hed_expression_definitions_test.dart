import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/hed_expression_definitions.dart';
import 'package:medialog_pdf_creator/src/formats/hed_expression_catalog.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

void main() {
  test('связывает все определения C03E со ссылками C041 в T7593', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final catalog = HedExpressionDefinitionCatalog.fromStream(stream);

    expect(catalog.definitions, hasLength(58));
    final expressionCatalog = HedExpressionCatalog.fromStream(stream);
    expect(expressionCatalog.entries, hasLength(58));
    expect(
      catalog.definitions.map((item) => item.index).toSet(),
      expressionCatalog.entries.map((item) => item.index).toSet(),
    );
    expect(catalog.activeIndices, hasLength(44));
    expect(catalog.unreferencedDefinitions, hasLength(14));
    expect(catalog.unresolvedActiveIndices, isEmpty);

    expect(
      catalog.unreferencedDefinitions.map((item) => item.index).toSet(),
      {
        256, 257, 258, 267, 273, 274, 287,
        288, 289, 290, 291, 297, 298, 299,
      },
    );
    expect(catalog.definitions.every((item) => item.numericFields.length == 5), isTrue);
    expect(catalog.definitions.every((item) => item.trailingByte == 0), isTrue);
  });

  test('сохраняет исходные поля одного определения C03E', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final catalog = HedExpressionDefinitionCatalog.fromStream(stream);
    final item = catalog.definitionsFor(259).single;

    expect(item.numericFields, [1182, 17, 13641, 17, 16191]);
    expect(item.trailingByte, 0);
    expect(item.rawPayload, hasLength(13));
  });
}
