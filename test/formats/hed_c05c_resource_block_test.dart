import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_c05c_resource_block.dart';
import 'package:medialog_pdf_creator/src/formats/hed_color_palette.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

void main() {
  test('декодирует 49 встроенных payload C013 в обоих блоках C05C файла T7593', () {
    final bytes = File('docs/T7593.HED').readAsBytesSync();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final records = stream.records.where((record) => record.id == 0xC05C).toList();

    expect(records, hasLength(2));
    final blocks = records
        .map((record) => HedC05CResourceBlock.fromRecord(
              record,
              sourceName: 'T7593.HED',
            ))
        .toList();

    expect(blocks.map((block) => block.c013EntryCount), [49, 49]);
    expect(blocks.map((block) => block.entries.length), [49, 49]);
    expect(blocks.map((block) => block.opaqueTail.length), [816, 504]);
    final topLevelPalette = stream.records.singleWhere((record) => record.id == 0xC025);
    for (final block in blocks) {
      final embeddedPalette = HedColorPalette.fromPayload(
        Uint8List.fromList(block.opaqueTail.sublist(0, 66)),
        sourceName: 'T7593.HED C05C tail',
      );
      expect(embeddedPalette.rawPayload, topLevelPalette.payload);
    }
    expect(blocks[0].entries.take(8).map((item) => item.index).toList(), [
      36, 40, 40, 40, 40, 40, 44, 40,
    ]);
    expect(blocks[0].entries, hasLength(49));
    expect(blocks[0].entries.first.numericParameters, [0xFFF4, 0, 0, 0x0190, 0]);
    expect(blocks[0].entries.first.markerByte, 0);
    expect(blocks[0].entries.first.resourceData, hasLength(40));
    final topLevelC013 = stream.records.where((record) => record.id == 0xC013).toList();
    expect(topLevelC013, hasLength(49));

    for (var index = 0; index < 49; index++) {
      expect(blocks[0].entries[index].rawPayload, topLevelC013[index].payload);
      expect(
        blocks[0].entries[index].rawPayload,
        blocks[1].entries[index].rawPayload,
      );
    }
  });

  test('поддерживает наблюдавшийся блок C05C с восемью элементами и сохраняет хвост', () {
    final external = Uint8List(28 + 8 * 53 + 170);
    external[0] = 0x00;
    external[1] = 0x7F;
    external[2] = 0x01;
    external[26] = 8;
    for (var index = 0; index < 8; index++) {
      final offset = 28 + index * 53;
      external[offset] = index + 1;
    }
    external[28 + 8 * 53] = 0x10;

    final payload = Uint8List(4)
      ..[0] = external.length & 0xFF
      ..[1] = (external.length >> 8) & 0xFF
      ..[2] = (external.length >> 16) & 0xFF
      ..[3] = (external.length >> 24) & 0xFF;
    final record = HedRecord(
      id: 0xC05C,
      offset: 0,
      payload: payload,
      externalData: external,
      externalDataOffset: 8,
    );

    final block = HedC05CResourceBlock.fromRecord(record);
    expect(block.c013EntryCount, 8);
    expect(block.entries, hasLength(8));
    expect(block.entries.first.index, 1);
    expect(block.opaqueTail, hasLength(170));
    expect(block.opaqueTail.first, 0x10);
  });

  test('отклоняет блок C05C, если объявленное число C013 выходит за размер данных', () {
    final external = Uint8List(28);
    external[26] = 1;
    final record = HedRecord(
      id: 0xC05C,
      offset: 0,
      payload: Uint8List(4),
      externalData: external,
      externalDataOffset: 4,
    );

    expect(
      () => HedC05CResourceBlock.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });

  test('отклоняет запись, не являющуюся C05C', () {
    final record = HedRecord(
      id: 0xC05B,
      offset: 0,
      payload: Uint8List(4),
      externalData: Uint8List(28),
      externalDataOffset: 8,
    );

    expect(
      () => HedC05CResourceBlock.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });
}
