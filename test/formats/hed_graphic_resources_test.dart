import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  test('assembles and decodes a C050 WMF containing a 24-bit DIB', () {
    final stream = HedReader(_wrapRecord(0xC050, _c050Payload())).read();
    final resources = const HedGraphicResourceReader().read(stream);

    expect(resources, hasLength(1));
    final resource = resources.single;
    expect(resource.recordId, 0xC050);
    expect(resource.chunkCount, 1);
    expect(resource.width, 1);
    expect(resource.height, 1);
    expect(resource.format, 'WMF / DIB 24-bit BI_RGB');
    expect(resource.pngBytes, isNotNull);

    final decoded = img.decodePng(resource.pngBytes!);
    expect(decoded, isNotNull);
    final pixel = decoded!.getPixel(0, 0);
    expect(pixel.r, 255);
    expect(pixel.g, 0);
    expect(pixel.b, 0);
  });

  test('decodes the real TEM6777 C050 resource split into 25 chunks', () async {
    final bytes = await File('docs/TEM6777.HED').readAsBytes();
    final stream = HedReader(bytes, sourceName: 'docs/TEM6777.HED').read();
    final resources = const HedGraphicResourceReader().read(stream);
    final c050 = resources.singleWhere((item) => item.recordId == 0xC050);

    expect(c050.chunkCount, 25);
    expect(c050.payload.length, 1575420);
    expect(c050.width, 773);
    expect(c050.height, 679);
    expect(c050.pngBytes, isNotNull);

    final c049 = resources.singleWhere((item) => item.recordId == 0xC049);
    expect(c049.chunkCount, 18);
    expect(c049.payload.length, 1128692);
    expect(c049.width, 577);
    expect(c049.height, 489);
    expect(c049.format, 'DIB 32-bit BI_BITFIELDS (без декодирования)');
    expect(c049.decodeError, contains('Интерпретация цветовых каналов'));
    expect(c049.pngBytes, isNull);
  });

  test('inspects a C049 32-bit BI_BITFIELDS header without decoding pixels', () {
    final stream = HedReader(_wrapRecord(0xC049, _c049Payload())).read();
    final resource = const HedGraphicResourceReader().read(stream).single;

    expect(resource.width, 2);
    expect(resource.height, 1);
    expect(resource.pngBytes, isNull);
    expect(resource.decodeError, contains('масок C049'));
    expect(resource.payload.length, 88);
  });

  test('keeps an unknown C049 payload intact and reports the failed inspection', () {
    final first = Uint8List(0xFFFF);
    final second = Uint8List.fromList([1, 2, 3]);
    final bytes = <int>[
      ..._wrapRecord(0xC049, first),
      ..._wrapRecord(0xC049, second),
    ];
    final resources = const HedGraphicResourceReader().read(HedReader(bytes).read());

    expect(resources, hasLength(1));
    expect(resources.single.chunkCount, 2);
    expect(resources.single.payload.length, 0xFFFF + 3);
    expect(resources.single.pngBytes, isNull);
    expect(resources.single.decodeError, isNotNull);
    expect(resources.single.payload.last, 3);
  });

  test('rejects a C050 whose external prefix length is inconsistent', () {
    final payload = _c050Payload();
    payload[36] = 0;
    payload[37] = 0;
    payload[38] = 0;
    payload[39] = 0;
    final stream = HedReader(_wrapRecord(0xC050, payload)).read();

    final resources = const HedGraphicResourceReader().read(stream);
    expect(resources, hasLength(1));
    expect(resources.single.decodeError, isNotNull);
    expect(resources.single.pngBytes, isNull);
  });
}

Uint8List _c049Payload() {
  const width = 2;
  const height = 1;
  final payload = Uint8List(40 + 40 + width * height * 4);
  final prefix = ByteData.sublistView(payload);
  // Последний DWORD наблюдаемого префикса содержит размер DIB-заголовка.
  prefix.setUint32(36, 40, Endian.little);
  prefix.setUint32(40, 40, Endian.little);
  prefix.setInt32(44, width, Endian.little);
  prefix.setInt32(48, height, Endian.little);
  prefix.setUint16(52, 1, Endian.little);
  prefix.setUint16(54, 32, Endian.little);
  prefix.setUint32(56, 3, Endian.little); // BI_BITFIELDS
  prefix.setUint32(60, width * height * 4, Endian.little);
  // Тестовые пиксели остаются непрозрачными: маски и порядок каналов не заданы.
  payload.setRange(80, 88, [0, 0, 255, 0, 0, 255, 0, 0]);
  return payload;
}

Uint8List _c050Payload() {
  final wmf = BytesBuilder();
  final header = ByteData(18);
  header.setUint16(0, 1, Endian.little);
  header.setUint16(2, 9, Endian.little);
  header.setUint16(4, 0x0300, Endian.little);
  header.setUint32(6, 52, Endian.little);
  header.setUint16(10, 0, Endian.little);
  header.setUint32(12, 35, Endian.little);
  header.setUint16(16, 0, Endian.little);
  wmf.add(header.buffer.asUint8List());

  final origin = ByteData(10);
  origin.setUint32(0, 5, Endian.little);
  origin.setUint16(4, 0x020C, Endian.little);
  origin.setInt16(6, 0, Endian.little);
  origin.setInt16(8, 0, Endian.little);
  wmf.add(origin.buffer.asUint8List());

  final dibRecord = ByteData(70);
  dibRecord.setUint32(0, 35, Endian.little);
  dibRecord.setUint16(4, 0x0B41, Endian.little);
  // Twenty bytes of META_DIBSTRETCHBLT parameters are zero.
  dibRecord.setUint32(26, 40, Endian.little);
  dibRecord.setInt32(30, 1, Endian.little);
  dibRecord.setInt32(34, 1, Endian.little);
  dibRecord.setUint16(38, 1, Endian.little);
  dibRecord.setUint16(40, 24, Endian.little);
  dibRecord.setUint32(42, 0, Endian.little);
  dibRecord.setUint32(46, 4, Endian.little);
  // One red pixel in bottom-up BGR order, plus row-alignment byte.
  dibRecord.setUint8(66, 0);
  dibRecord.setUint8(67, 0);
  dibRecord.setUint8(68, 255);
  dibRecord.setUint8(69, 0);
  wmf.add(dibRecord.buffer.asUint8List());

  final eof = ByteData(6);
  eof.setUint32(0, 3, Endian.little);
  eof.setUint16(4, 0, Endian.little);
  wmf.add(eof.buffer.asUint8List());

  final wmfBytes = wmf.toBytes();
  final payload = Uint8List(40 + wmfBytes.length);
  final prefix = ByteData.sublistView(payload);
  prefix.setUint32(36, wmfBytes.length, Endian.little);
  payload.setRange(40, payload.length, wmfBytes);
  return payload;
}

Uint8List _wrapRecord(int id, List<int> payload) {
  final bytes = Uint8List(4 + payload.length);
  final header = ByteData.sublistView(bytes);
  header.setUint16(0, id, Endian.little);
  header.setUint16(2, payload.length, Endian.little);
  bytes.setRange(4, bytes.length, payload);
  return bytes;
}
