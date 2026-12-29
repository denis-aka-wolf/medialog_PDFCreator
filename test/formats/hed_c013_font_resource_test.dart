import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_c013_font_resource.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

HedRecord _record(List<int> payload) =>
    HedRecord(id: 0xC013, offset: 0x40, payload: Uint8List.fromList(payload));

void main() {
  test('decodes the confirmed 53-byte C013 field boundaries', () {
    final payload = <int>[
      0x24, 0x00, // index 36
      0xF4, 0xFF, 0, 0, 0, 0, 0, 0, 0x90, 0x01,
      0x01,
      ...List<int>.generate(40, (index) => index == 5 ? 0x41 : 0),
    ];
    final parsed = HedC013FontResource.fromRecord(_record(payload));

    expect(parsed.index, 36);
    expect(parsed.parameters, [0xFFF4, 0, 0, 0, 0x0190]);
    expect(parsed.marker, 1);
    expect(parsed.resourceBlock, hasLength(40));
    expect(parsed.rawPayload, payload);
  });

  test('does not assign a semantic name to printable resource bytes', () {
    final resource = List<int>.filled(40, 0);
    resource.setRange(8, 13, 'Arial'.codeUnits);
    final parsed = HedC013FontResource.fromRecord(_record([
      1, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0,
      ...resource,
    ]));

    expect(parsed.printableAsciiRuns, contains('Arial'));
  });

  test('rejects payloads that do not match the observed 53-byte layout', () {
    expect(
      () => HedC013FontResource.fromRecord(_record(List<int>.filled(52, 0))),
      throwsA(isA<Exception>()),
    );
  });

  test('parses all 49 top-level C013 resources in T7593', () {
    final stream = HedReader(
      File('docs/T7593.HED').readAsBytesSync(),
      sourceName: 'T7593.HED',
    ).read();
    final records = stream.records.where((record) => record.id == 0xC013);
    final parsed = records
        .map((record) => HedC013FontResource.fromRecord(
              record,
              sourceName: stream.sourceName,
            ))
        .toList();

    expect(parsed, hasLength(49));
    expect(parsed.every((item) => item.parameters.length == 5), isTrue);
    expect(parsed.every((item) => item.resourceBlock.length == 40), isTrue);
    expect(parsed.any((item) => item.printableAsciiRuns.contains('Arial')), isTrue);
    expect(parsed.any((item) => item.printableAsciiRuns.any(
          (run) => run.contains('Times New Roman'),
        )), isTrue);
  });
}
