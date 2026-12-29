import 'dart:io';
import 'dart:typed_data';

import 'package:medialog_pdf_creator/src/formats/hed_c042_text_record.dart';
import 'package:medialog_pdf_creator/src/formats/hed_reader.dart';
import 'package:test/test.dart';

HedRecord _record(int rawCode, List<int> textBytes) {
  final payload = Uint8List(2 + textBytes.length);
  payload[0] = rawCode & 0xFF;
  payload[1] = (rawCode >> 8) & 0xFF;
  payload.setRange(2, payload.length, textBytes);
  return HedRecord(id: 0xC042, offset: 0x120, payload: payload);
}

List<HedC042TextRecord> _readSample(String fileName) {
  final bytes = File('docs/$fileName').readAsBytesSync();
  final stream = HedReader(bytes, sourceName: fileName).read();
  return stream.records
      .where((record) => record.id == 0xC042)
      .map((record) => HedC042TextRecord.fromRecord(
            record,
            sourceName: fileName,
          ))
      .toList();
}

void main() {
  test('сохраняет исходный WORD и отдельно результат преобразования обработчика', () {
    final cases = [
      (0, 0),
      (1, 0),
      (2, 0),
      (3, 1),
      (16, 14),
      (144, 142),
      (656, 654),
      (0xFFFF, 0xFFFD),
    ];

    for (final (raw, adjusted) in cases) {
      final parsed = HedC042TextRecord.fromRecord(_record(raw, [0xC8, 0xD1]));
      expect(parsed.rawCode, raw);
      expect(parsed.handlerAdjustedCode, adjusted);
      expect(parsed.textBytes, [0xC8, 0xD1]);
      expect(parsed.rawPayload, [raw & 0xFF, (raw >> 8) & 0xFF, 0xC8, 0xD1]);
    }
  });

  test('допускает C042 с пустой текстовой частью', () {
    final parsed = HedC042TextRecord.fromRecord(_record(16, []));

    expect(parsed.rawCode, 16);
    expect(parsed.handlerAdjustedCode, 14);
    expect(parsed.textBytes, isEmpty);
    expect(parsed.rawPayload, [16, 0]);
  });

  test('отклоняет payload короче одного WORD', () {
    final record = HedRecord(
      id: 0xC042,
      offset: 10,
      payload: Uint8List.fromList([0x10]),
    );

    expect(
      () => HedC042TextRecord.fromRecord(record, sourceName: 'broken.HED'),
      throwsA(isA<Exception>()),
    );
  });

  test('отклоняет запись с другим идентификатором', () {
    final record = HedRecord(
      id: 0xC041,
      offset: 10,
      payload: Uint8List.fromList([0x10, 0]),
    );

    expect(
      () => HedC042TextRecord.fromRecord(record),
      throwsA(isA<Exception>()),
    );
  });

  test('HEAD79 содержит один пустой текстовый блок с исходным кодом 16', () {
    final records = _readSample('HEAD79.HED');

    expect(records, hasLength(1));
    expect(records.single.rawCode, 16);
    expect(records.single.handlerAdjustedCode, 14);
    expect(records.single.textBytes, isEmpty);
  });

  test('FOOT79 содержит пять текстовых блоков с повторяемыми кодами', () {
    final records = _readSample('FOOT79.HED');

    expect(records, hasLength(5));
    expect(records.map((record) => record.rawCode), [144, 656, 144, 656, 144]);
    expect(records.map((record) => record.handlerAdjustedCode), [142, 654, 142, 654, 142]);
    expect(records.first.textBytes, everyElement(0x5F));
  });

  test('T7593 содержит шесть наблюдавшихся значений первого WORD C042', () {
    final records = _readSample('T7593.HED');
    final frequencies = <int, int>{};

    for (final record in records) {
      frequencies.update(record.rawCode, (count) => count + 1, ifAbsent: () => 1);
    }

    expect(records, hasLength(291));
    expect(frequencies, {
      11: 159,
      19: 114,
      274: 11,
      2059: 4,
      18: 2,
      147: 1,
    });
  });
}
