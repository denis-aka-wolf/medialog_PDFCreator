import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';
import 'package:test/test.dart';

void main() {
  group('DocumentSourceRef', () {
    test('serializes a template by type and database id', () {
      const source = DocumentSourceRef.template(7593);

      expect(source.toJson(), <String, Object?>{
        'type': 'TEMPLATE',
        'id': 7593,
      });
      expect(source.toString(), 'TEMPLATE:7593');
    });

    test('round-trips the typed source reference', () {
      const source = DocumentSourceRef.template(7593);

      expect(DocumentSourceRef.fromJson(source.toJson()), source);
    });

    test('rejects an unknown source type', () {
      expect(
        () => DocumentSourceRef.fromJson(<String, Object?>{
          'type': 'UNKNOWN',
          'id': 7593,
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a missing or invalid id', () {
      expect(
        () => DocumentSourceRef.fromJson(<String, Object?>{
          'type': 'TEMPLATE',
          'id': '7593',
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
