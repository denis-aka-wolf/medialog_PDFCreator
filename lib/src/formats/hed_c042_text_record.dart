import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Структурная модель текстовой записи C042.
///
/// Payload начинается с WORD, после которого идут байты текстового блока.
/// Назначение WORD не установлено. H5KRNL32 преобразует это значение перед
/// дальнейшей обработкой: значения 0..2 превращаются в 0, остальные
/// уменьшаются на 2. Это наблюдаемое преобразование обработчика, а не
/// доказательство того, что WORD является номером шрифта или стилем.
class HedC042TextRecord {
  HedC042TextRecord._({
    required this.rawCode,
    required this.handlerAdjustedCode,
    required this.textBytes,
    required this.rawPayload,
  });

  static const recordId = 0xC042;

  /// Исходный первый WORD payload без изменений.
  final int rawCode;

  /// Результат нормализации первого WORD, наблюдавшейся в H5KRNL32.
  ///
  /// Название намеренно не приписывает коду смысловой категории.
  final int handlerAdjustedCode;

  /// Байты после первого WORD. Кодировка и управляющие байты сохраняются.
  final Uint8List textBytes;

  /// Полная исходная полезная нагрузка C042.
  final Uint8List rawPayload;

  factory HedC042TextRecord.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C042 text record, got 0x\${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.length < 2) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'C042 payload must contain its leading WORD',
      );
    }

    final rawCode = record.payload[0] | (record.payload[1] << 8);
    final adjustedCode = rawCode <= 2 ? 0 : rawCode - 2;

    return HedC042TextRecord._(
      rawCode: rawCode,
      handlerAdjustedCode: adjustedCode,
      textBytes: Uint8List.fromList(record.payload.sublist(2)),
      rawPayload: Uint8List.fromList(record.payload),
    );
  }
}
