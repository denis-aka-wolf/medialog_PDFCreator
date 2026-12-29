import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  test('builds a recursive inventory and resolves active C041 indices', () {
    final nestedState = _record(0xC040, List<int>.generate(20, (index) => index));
    final nestedText = _record(0xC042, [0x03, 0x00, 0x41, 0x42]);
    final nested = Uint8List.fromList([...nestedState, ...nestedText]);
    final wrapperPayload = Uint8List(4 + nested.length);
    ByteData.sublistView(wrapperPayload)
        .setUint32(0, nested.length, Endian.little);
    wrapperPayload.setRange(4, wrapperPayload.length, nested);

    final c03e = _record(0xC03E, [
      0x34, 0x12,
      1, 0, 2, 0, 3, 0, 4, 0, 5, 0,
      0x7F,
    ]);
    final c03f = _record(0xC03F, [
      0x34, 0x12, 0x46, 0x49, 0x45, 0x4C, 0x44, 0,
    ]);
    final c041 = _record(0xC041, [
      0x34, 0x12,
      1, 0, 2, 0, 3, 0, 4, 0, 5, 0,
      0x7F,
    ]);
    final c04b = _record(0xC04B, wrapperPayload);
    final root = HedReader([
      ...c03e,
      ...c03f,
      ...c041,
      ...c04b,
    ], sourceName: 'synthetic').read();

    final inventory = HedStreamInventory.fromStream(root);

    expect(inventory.streams, hasLength(2));
    expect(inventory.totalRecordCount, 6);
    expect(inventory.streams.first.c03eDefinitionCount, 1);
    expect(inventory.streams.first.c03fExpressionCount, 1);
    expect(inventory.streams.first.c041References.single.index, 0x1234);
    expect(inventory.streams.first.unresolvedC041Indices, isEmpty);
    expect(inventory.streams.last.parentWrapper, contains('0xC04B'));
    expect(inventory.streams.last.textFlow.fragments, isNotEmpty);
    expect(inventory.streams.last.c040Records.single.words, [
      0x0100, 0x0302, 0x0504, 0x0706, 0x0908,
      0x0B0A, 0x0D0C, 0x0F0E, 0x1110, 0x1312,
    ]);
  });

  test('keeps malformed C05B marker diagnostics without losing inventory', () {
    final external = <int>[123, 123, 82, 125, 91];
    final envelope = Uint8List(8 + external.length);
    final data = ByteData.sublistView(envelope);
    data.setUint16(0, 0xC05B, Endian.little);
    data.setUint16(2, 4, Endian.little);
    data.setUint32(4, external.length, Endian.little);
    envelope.setRange(8, envelope.length, external);
    final stream = HedReader(envelope).read();

    final inventory = HedStreamInventory.fromStream(stream);

    expect(inventory.streams.single.recordCounts[0xC05B], 1);
    expect(inventory.streams.single.externalTextReferences, isEmpty);
    expect(inventory.streams.single.externalTextDiagnostics, hasLength(1));
  });

  test('keeps C019 variants as raw WORD sequences in the inventory', () {
    final payload = <int>[
      0x03, 0x00,
      ...List<int>.generate(30, (index) => index + 1),
    ];
    final stream = HedReader(_record(0xC019, payload)).read();
    final inventory = HedStreamInventory.fromStream(stream);

    expect(inventory.streams.single.c019Records, hasLength(1));
    expect(inventory.streams.single.c019Records.single.variantTag, 3);
    expect(inventory.streams.single.c019Records.single.words, hasLength(16));
    expect(inventory.streams.single.c019Records.single.matchesObservedLayout, isTrue);
  });

  test('recursively inventories both nested streams in T7593', () async {
    final bytes = await File('docs/T7593.HED').readAsBytes();
    final stream = HedReader(bytes, sourceName: 'T7593.HED').read();
    final inventory = HedStreamInventory.fromStream(stream);

    expect(inventory.streams, hasLength(3));
    expect(inventory.streams.first.recordCount, 1142);
    expect(inventory.streams.skip(1).every((item) => item.parentWrapper != null), isTrue);
    expect(
      inventory.streams.map((item) => item.parentWrapper ?? '').join(' '),
      allOf(contains('0xC04B'), contains('0xC04D')),
    );
    expect(inventory.streams.first.c041References, hasLength(44));
    expect(inventory.streams.first.c03fExpressionCount, 58);
    expect(inventory.streams.first.c001Headers, hasLength(1));
    expect(inventory.streams.first.c001Headers.single.leadingDword, 292);
    expect(inventory.streams.first.c042Records, hasLength(291));
    expect(inventory.streams.first.textFlow.fragments, hasLength(291));
    expect(inventory.streams.first.c013FontResources, hasLength(49));
    expect(inventory.streams.first.c01cControlRecords, hasLength(291));
    expect(inventory.streams.first.c05cResourceBlocks, hasLength(2));
    expect(inventory.streams.first.c05cResourceBlocks.map((block) => block.c013EntryCount), [49, 49]);
    expect(inventory.streams.first.c05cResourceBlocks.map((block) => block.opaqueTail.length), [816, 504]);
    expect(
      inventory.streams.first.externalDataBlocks
          .where((block) => block.recordId == 0xC05E)
          .map((block) => block.length),
      [1312, 968],
    );
    expect(inventory.totalRecordCount, greaterThan(1142));
  });


  test('builds the complete structural inventory for TEM7624', () async {
    final bytes = await File('docs/TEM7624.HED').readAsBytes();
    final stream = HedReader(bytes, sourceName: 'TEM7624.HED').read();
    final inventory = HedStreamInventory.fromStream(stream);

    expect(inventory.streams, hasLength(3));
    final root = inventory.streams.first;
    expect(root.c03eDefinitionCount, 10);
    expect(root.c03fExpressionCount, 10);
    expect(root.c041References, hasLength(10));
    expect(root.unresolvedC041Indices, isEmpty);
    expect(root.c042Records, hasLength(72));
    expect(root.textFlow.fragments, hasLength(72));
    expect(root.c040Records, hasLength(82));
    expect(root.c019Records, hasLength(9));
    expect(root.c013FontResources, hasLength(27));
    expect(root.c01cControlRecords, hasLength(72));
    expect(inventory.totalRecordCount, greaterThan(250));
  });

  test('inventories the real FOOT79 state and paragraph records', () async {
    final bytes = await File('docs/FOOT79.HED').readAsBytes();
    final stream = HedReader(bytes, sourceName: 'FOOT79.HED').read();
    final inventory = HedStreamInventory.fromStream(stream);

    expect(inventory.streams, hasLength(1));
    expect(inventory.streams.single.c040Records, hasLength(12));
    expect(inventory.streams.single.c019Records, hasLength(5));
    expect(inventory.streams.single.c042Records, hasLength(5));
    expect(inventory.streams.single.c013FontResources, hasLength(3));
    expect(inventory.streams.single.c01cControlRecords, hasLength(5));
    expect(inventory.streams.single.c001Headers.single.leadingDword, 5);
    expect(inventory.streams.single.c05cResourceBlocks, isEmpty);
  });
}

Uint8List _record(int id, List<int> payload) {
  final bytes = Uint8List(4 + payload.length);
  final data = ByteData.sublistView(bytes);
  data.setUint16(0, id, Endian.little);
  data.setUint16(2, payload.length, Endian.little);
  bytes.setRange(4, bytes.length, payload);
  return bytes;
}
