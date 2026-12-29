import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_expression_definitions.dart';
import 'package:medialog_pdf_creator/src/formats/hed_expression_catalog.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:medialog_pdf_creator/src/formats/hed_c041_expression_reference.dart';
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
    expect(catalog.references, hasLength(44));
    expect(catalog.references.every((item) => item.numericParameters.length == 5), isTrue);
    expect(catalog.references.every((item) => item.markerByte == 1), isTrue);
    expect(catalog.references.every((item) => item.trailingBytes.isNotEmpty), isTrue);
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



  test('разбирает оба наблюдаемых варианта C03E в TEM7624', () {
    final bytes = File('docs/TEM7624.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'TEM7624.HED').read();
    final catalog = HedExpressionDefinitionCatalog.fromStream(stream);

    expect(catalog.definitions, hasLength(10));
    expect(
      catalog.definitions.where((item) => item.rawPayload.length == 17),
      hasLength(2),
    );
    expect(
      catalog.definitions.where((item) => item.rawPayload.length == 13),
      hasLength(8),
    );

    final date = catalog.definitionsFor(16).single;
    expect(date.numericFields, [0x3ff8, 7, 0x3ff8, 5, 0x3f3f, 0x3f3f, 0x3f3f]);
    expect(date.trailingByte, 0);
    expect(date.rawPayload, hasLength(17));

    final age = catalog.definitionsFor(15).single;
    expect(age.numericFields, [0x3ff8, 3, 0x01b2, 1, 0x3f3f, 0x3f3f, 0x3f3f]);
    expect(age.trailingByte, 0);
    expect(age.rawPayload, hasLength(17));

    expect(catalog.definitions.every((item) => item.trailingByte == 0), isTrue);
    expect(catalog.references, hasLength(10));
    expect(catalog.unresolvedActiveIndices, isEmpty);

    final expressionCatalog = HedExpressionCatalog.fromStream(stream);
    expect(expressionCatalog.entries, hasLength(10));
    expect(
      catalog.definitions.map((item) => item.index).toSet(),
      expressionCatalog.entries.map((item) => item.index).toSet(),
    );
  });

  test('разбирает 12-байтовое определение C03E без завершающего BYTE', () {
    final payload = Uint8List.fromList([
      0x34, 0x12,
      1, 0, 2, 0, 3, 0, 4, 0, 5, 0,
    ]);
    final definition = HedExpressionDefinition.fromRecord(
      HedRecord(id: 0xC03E, offset: 0x713, payload: payload),
      sourceName: 'C03E-12-byte-fixture',
    );

    expect(definition.index, 0x1234);
    expect(definition.numericFields, [1, 2, 3, 4, 5]);
    expect(definition.trailingByte, isNull);
    expect(definition.rawPayload, payload);
    expect(definition.rawPayload, hasLength(12));
  });

  test('разбирает 14-байтовое определение C03E как индекс и шесть WORD', () {
    final payload = Uint8List.fromList([
      0x34, 0x12,
      1, 0, 2, 0, 3, 0, 4, 0, 5, 0, 6, 0,
    ]);
    final definition = HedExpressionDefinition.fromRecord(
      HedRecord(id: 0xC03E, offset: 0x739, payload: payload),
      sourceName: 'C03E-14-byte-fixture',
    );

    expect(definition.index, 0x1234);
    expect(definition.numericFields, [1, 2, 3, 4, 5, 6]);
    expect(definition.trailingByte, isNull);
    expect(definition.rawPayload, payload);
    expect(definition.rawPayload, hasLength(14));
  });

  test('разбирает 21-байтовое определение C03E и сохраняет все девять WORD', () {
    final payload = Uint8List.fromList([
      0x34, 0x12,
      1, 0, 2, 0, 3, 0, 4, 0, 5, 0, 6, 0, 7, 0, 8, 0, 9, 0,
      0,
    ]);
    final definition = HedExpressionDefinition.fromRecord(
      HedRecord(id: 0xC03E, offset: 0x6C8, payload: payload),
      sourceName: 'C03E-21-byte-fixture',
    );

    expect(definition.index, 0x1234);
    expect(definition.numericFields, [1, 2, 3, 4, 5, 6, 7, 8, 9]);
    expect(definition.trailingByte, 0);
    expect(definition.rawPayload, payload);
    expect(definition.rawPayload, hasLength(21));
  });

  test('разбирает точные преамбулы C041 и сохраняет хвостовые байты', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final references = stream.records
        .where((record) => record.id == 0xC041)
        .map((record) => HedC041ExpressionReference.fromRecord(
              record,
              sourceName: 'T7593.HED',
            ))
        .toList();

    final field = references.singleWhere((item) => item.index == 283);
    expect(field.numericParameters, [0, 2, 1, 42, 40]);
    expect(field.markerByte, 1);
    expect(
      String.fromCharCodes(field.trailingBytes),
      '{{R}[T]DATA_FOR_LEGAL_REPRESENT.OTCHESTVO}',
    );

    final formula = references.singleWhere((item) => item.index == 269);
    expect(formula.numericParameters, [0, 3, 1, 139, 40]);
    expect(formula.markerByte, 1);
    expect(String.fromCharCodes(formula.trailingBytes), startsWith('{=if(isnull('));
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
