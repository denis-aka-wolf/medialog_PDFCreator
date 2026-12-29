import 'hed_c040_state_record.dart';
import 'hed_c041_expression_reference.dart';
import 'hed_reader.dart';

/// Снимок C040/C041 вместе с ближайшими записями исходного потока.
///
/// Это диагностическая модель: соседство и числовые поля сохраняются без
/// предположений о координатах, абзацах или семантике внутренних WORD.
class HedStateRecordSnapshot {
  const HedStateRecordSnapshot({
    required this.ordinal,
    required this.recordId,
    required this.offset,
    required this.payloadLength,
    required this.previousRecordId,
    required this.previousPayloadLength,
    required this.zeroBytesBefore,
    required this.nextRecordId,
    required this.nextPayloadLength,
    required this.zeroBytesAfter,
    required this.words,
    required this.expressionIndex,
    required this.expressionParameters,
    required this.expressionMarker,
    required this.expressionTrailingBytesHex,
  });

  final int ordinal;
  final int recordId;
  final int offset;
  final int payloadLength;
  final int? previousRecordId;
  final int? previousPayloadLength;
  final int zeroBytesBefore;
  final int? nextRecordId;
  final int? nextPayloadLength;
  final int zeroBytesAfter;

  /// Заполнено только для C040: десять исходных WORD.
  final List<int>? words;

  /// Заполнено только для C041.
  final int? expressionIndex;
  final List<int>? expressionParameters;
  final int? expressionMarker;
  final String? expressionTrailingBytesHex;

  Map<String, Object?> toJson() => {
        'ordinal': ordinal,
        'recordId': _hexWord(recordId),
        'offset': offset,
        'payloadLength': payloadLength,
        'previousRecordId': _hexNullableWord(previousRecordId),
        'previousPayloadLength': previousPayloadLength,
        'zeroBytesBefore': zeroBytesBefore,
        'nextRecordId': _hexNullableWord(nextRecordId),
        'nextPayloadLength': nextPayloadLength,
        'zeroBytesAfter': zeroBytesAfter,
        if (words != null) 'words': words,
        if (expressionIndex != null) 'expressionIndex': expressionIndex,
        if (expressionParameters != null)
          'expressionParameters': expressionParameters,
        if (expressionMarker != null) 'expressionMarker': expressionMarker,
        if (expressionTrailingBytesHex != null)
          'expressionTrailingBytesHex': expressionTrailingBytesHex,
      };

  static String? _hexNullableWord(int? value) =>
      value == null ? null : _hexWord(value);

  static String _hexWord(int value) =>
      '0x${value.toRadixString(16).padLeft(4, '0').toUpperCase()}';
}

/// Извлекает C040/C041 и их локальный контекст без потери порядка потока.
class HedStateSnapshotAnalyzer {
  const HedStateSnapshotAnalyzer();

  List<HedStateRecordSnapshot> analyze(HedStream stream) {
    final nodes = <_RecordNode>[];
    _RecordNode? previous;
    var pendingZeroBytes = 0;

    for (final entry in stream.entries) {
      if (entry is HedZeroRegion) {
        pendingZeroBytes += entry.length;
        continue;
      }
      if (entry is! HedRecord) continue;

      final current = _RecordNode(
        record: entry,
        ordinal: nodes.length,
      );
      if (previous != null) {
        previous.next = current;
        previous.zeroBytesAfter = pendingZeroBytes;
        current.previous = previous;
        current.zeroBytesBefore = pendingZeroBytes;
      }
      nodes.add(current);
      previous = current;
      pendingZeroBytes = 0;
    }

    final snapshots = <HedStateRecordSnapshot>[];
    for (final node in nodes) {
      final record = node.record;
      if (record.id != HedC040StateRecord.recordId &&
          record.id != HedC041ExpressionReference.recordId) {
        continue;
      }

      final words = record.id == HedC040StateRecord.recordId
          ? HedC040StateRecord.fromRecord(
              record,
              sourceName: stream.sourceName,
            ).words
          : null;
      final reference = record.id == HedC041ExpressionReference.recordId
          ? HedC041ExpressionReference.fromRecord(
              record,
              sourceName: stream.sourceName,
            )
          : null;

      snapshots.add(HedStateRecordSnapshot(
        ordinal: node.ordinal,
        recordId: record.id,
        offset: record.offset,
        payloadLength: record.payload.length,
        previousRecordId: node.previous?.record.id,
        previousPayloadLength: node.previous?.record.payload.length,
        zeroBytesBefore: node.zeroBytesBefore,
        nextRecordId: node.next?.record.id,
        nextPayloadLength: node.next?.record.payload.length,
        zeroBytesAfter: node.zeroBytesAfter,
        words: words,
        expressionIndex: reference?.index,
        expressionParameters: reference?.numericParameters,
        expressionMarker: reference?.markerByte,
        expressionTrailingBytesHex: reference == null
            ? null
            : reference.trailingBytes
                .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
                .join(),
      ));
    }

    return List.unmodifiable(snapshots);
  }
}

class _RecordNode {
  _RecordNode({required this.record, required this.ordinal});

  final HedRecord record;
  final int ordinal;
  _RecordNode? previous;
  _RecordNode? next;
  int zeroBytesBefore = 0;
  int zeroBytesAfter = 0;
}
