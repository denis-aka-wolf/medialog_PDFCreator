import 'hed_reader.dart';

/// Пара соседних записей верхнеуровневого потока HED.
///
/// [zeroBytesBetween] фиксирует количество байтов из HedZeroRegion между
/// записями. Оно не называется выравниванием или разделителем: назначение
/// нулевых участков пока не установлено.
class HedRecordTransition {
  const HedRecordTransition({
    required this.previousRecordId,
    required this.nextRecordId,
    required this.zeroBytesBetween,
    required this.count,
    required this.offsetPairs,
  });

  final int previousRecordId;
  final int nextRecordId;
  final int zeroBytesBetween;
  final int count;
  final List<HedRecordOffsetPair> offsetPairs;
}

/// Смещения двух записей, образующих наблюдаемую пару.
class HedRecordOffsetPair {
  const HedRecordOffsetPair({
    required this.previousOffset,
    required this.nextOffset,
  });

  final int previousOffset;
  final int nextOffset;
}

/// Сводка фактического соседства записей в одном HED-потоке.
///
/// Анализатор не объединяет записи в страницы, абзацы или команды. Он
/// сохраняет только наблюдаемую последовательность, включая длину нулевого
/// участка между двумя соседними записями.
class HedRecordTransitionAnalyzer {
  const HedRecordTransitionAnalyzer();

  List<HedRecordTransition> analyze(HedStream stream) {
    final grouped = <_TransitionKey, List<HedRecordOffsetPair>>{};
    HedRecord? previous;
    var zeroBytesBetween = 0;

    for (final entry in stream.entries) {
      if (entry is HedZeroRegion) {
        zeroBytesBetween += entry.length;
        continue;
      }
      if (entry is! HedRecord) continue;

      if (previous != null) {
        final key = _TransitionKey(
          previous.id,
          entry.id,
          zeroBytesBetween,
        );
        grouped.putIfAbsent(key, () => <HedRecordOffsetPair>[]).add(
              HedRecordOffsetPair(
                previousOffset: previous.offset,
                nextOffset: entry.offset,
              ),
            );
      }

      previous = entry;
      zeroBytesBetween = 0;
    }

    final transitions = grouped.entries.map((entry) {
      final key = entry.key;
      final pairs = List<HedRecordOffsetPair>.unmodifiable(entry.value);
      return HedRecordTransition(
        previousRecordId: key.previousRecordId,
        nextRecordId: key.nextRecordId,
        zeroBytesBetween: key.zeroBytesBetween,
        count: pairs.length,
        offsetPairs: pairs,
      );
    }).toList();

    transitions.sort((a, b) {
      final previous = a.previousRecordId.compareTo(b.previousRecordId);
      if (previous != 0) return previous;
      final next = a.nextRecordId.compareTo(b.nextRecordId);
      if (next != 0) return next;
      return a.zeroBytesBetween.compareTo(b.zeroBytesBetween);
    });

    return List.unmodifiable(transitions);
  }
}

class _TransitionKey {
  const _TransitionKey(
    this.previousRecordId,
    this.nextRecordId,
    this.zeroBytesBetween,
  );

  final int previousRecordId;
  final int nextRecordId;
  final int zeroBytesBetween;

  @override
  bool operator ==(Object other) =>
      other is _TransitionKey &&
      previousRecordId == other.previousRecordId &&
      nextRecordId == other.nextRecordId &&
      zeroBytesBetween == other.zeroBytesBetween;

  @override
  int get hashCode =>
      Object.hash(previousRecordId, nextRecordId, zeroBytesBetween);
}
