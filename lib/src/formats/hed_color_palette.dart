import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Одно значение Windows COLORREF, сохранённое в палитре HED C025.
class HedColorRef {
  const HedColorRef(this.value);

  /// Исходный DWORD COLORREF. Windows хранит его в виде 0x00BBGGRR.
  final int value;

  int get red => value & 0xFF;
  int get green => (value >> 8) & 0xFF;
  int get blue => (value >> 16) & 0xFF;
}

/// Палитра из 16 значений COLORREF, сохранённая в записи C025.
class HedColorPalette {
  HedColorPalette._(this.colors, this.rawPayload);

  static const recordId = 0xC025;
  static const observedEntryCount = 16;

  final List<HedColorRef> colors;
  final Uint8List rawPayload;

  factory HedColorPalette.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C025 palette record, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    return HedColorPalette.fromPayload(
      record.payload,
      sourceName: sourceName,
      offset: record.offset,
    );
  }

  /// Декодирует отдельную 66-байтовую полезную нагрузку C025, в том числе
  /// встроенную в более крупный ресурсный блок, например в хвост C05C.
  factory HedColorPalette.fromPayload(
    Uint8List payload, {
    String sourceName = '<memory>',
    int offset = 0,
  }) {
    if (payload.length != 2 + observedEntryCount * 4) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: offset,
        message: 'C025 payload must be 66 bytes, got ${payload.length}',
      );
    }

    final count = payload[0] | (payload[1] << 8);
    if (count != observedEntryCount) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: offset,
        message: 'C025 declares $count entries, expected $observedEntryCount',
      );
    }

    final colors = <HedColorRef>[];
    for (var index = 0; index < count; index++) {
      final itemOffset = 2 + index * 4;
      final value = payload[itemOffset] |
          (payload[itemOffset + 1] << 8) |
          (payload[itemOffset + 2] << 16) |
          (payload[itemOffset + 3] << 24);
      colors.add(HedColorRef(value));
    }

    return HedColorPalette._(
      List.unmodifiable(colors),
      Uint8List.fromList(payload),
    );
  }

}
