import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Одна 53-байтовая полезная нагрузка C013, встроенная во внешний блок C05C.
class HedC013ResourceEntry {
  HedC013ResourceEntry._(
    this.index,
    this.numericParameters,
    this.markerByte,
    this.resourceData,
    this.rawPayload,
  );

  final int index;
  final List<int> numericParameters;
  final int markerByte;
  final Uint8List resourceData;
  final Uint8List rawPayload;

  static const payloadLength = 53;

  factory HedC013ResourceEntry.fromBytes(
    Uint8List bytes, {
    required int offset,
    String sourceName = '<memory>',
  }) {
    if (bytes.length != payloadLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: offset,
        message: 'Embedded C013 payload must be 53 bytes, got ${bytes.length}',
      );
    }
    final parameters = <int>[];
    for (var itemOffset = 2; itemOffset < 12; itemOffset += 2) {
      parameters.add(bytes[itemOffset] | (bytes[itemOffset + 1] << 8));
    }
    return HedC013ResourceEntry._(
      bytes[0] | (bytes[1] << 8),
      List.unmodifiable(parameters),
      bytes[12],
      Uint8List.fromList(bytes.sublist(13)),
      Uint8List.fromList(bytes),
    );
  }
}

/// Разобранная внешняя структура ресурсного блока C05C.
///
/// Наблюдаемая структура: заголовок 28 байт (14 WORD), затем указанное
/// последним WORD заголовка количество 53-байтовых payload C013, затем
/// непрозрачный хвост. Поля заголовка и содержимое хвоста сохраняются без
/// интерпретации.
class HedC05CResourceBlock {
  HedC05CResourceBlock._({
    required this.headerWords,
    required this.entries,
    required this.opaqueTail,
    required this.rawData,
  });

  static const recordId = 0xC05C;
  static const headerLength = 28;
  static const headerWordCount = 14;

  final List<int> headerWords;
  final List<HedC013ResourceEntry> entries;
  final Uint8List opaqueTail;
  final Uint8List rawData;

  /// Последний WORD наблюдаемого 28-байтового заголовка задаёт количество C013.
  int get c013EntryCount => headerWords[13];

  factory HedC05CResourceBlock.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C05C resource block, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }

    final data = record.externalData;
    if (data == null) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'C05C record has no external data block',
      );
    }
    if (data.length < headerLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.externalDataOffset ?? record.endOffset,
        message: 'C05C external block is shorter than its 28-byte header',
      );
    }

    final headerWords = <int>[];
    for (var index = 0; index < headerWordCount; index++) {
      final offset = index * 2;
      headerWords.add(data[offset] | (data[offset + 1] << 8));
    }

    final count = headerWords[13];
    final entriesLength = count * HedC013ResourceEntry.payloadLength;
    final entriesEnd = headerLength + entriesLength;
    if (entriesEnd > data.length) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: (record.externalDataOffset ?? record.endOffset) + headerLength,
        message: 'C05C declares $count C013 entries ($entriesLength bytes), but only ${data.length - headerLength} bytes remain',
      );
    }

    final entries = <HedC013ResourceEntry>[];
    for (var index = 0; index < count; index++) {
      final start = headerLength +
          index * HedC013ResourceEntry.payloadLength;
      final payload = Uint8List.fromList(
        data.sublist(start, start + HedC013ResourceEntry.payloadLength),
      );
      entries.add(HedC013ResourceEntry.fromBytes(
        payload,
        offset: (record.externalDataOffset ?? record.endOffset) + start,
        sourceName: sourceName,
      ));
    }

    return HedC05CResourceBlock._(
      headerWords: List.unmodifiable(headerWords),
      entries: List.unmodifiable(entries),
      opaqueTail: Uint8List.fromList(data.sublist(entriesEnd)),
      rawData: Uint8List.fromList(data),
    );
  }
}
