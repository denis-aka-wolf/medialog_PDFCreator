import 'hed_c019_record.dart';
import 'hed_c01c_control_record.dart';
import 'hed_c040_state_record.dart';
import 'hed_c041_expression_reference.dart';
import 'hed_c042_text_record.dart';
import 'hed_reader.dart';

/// Builds ordered text-fragment candidates while retaining the closest
/// preceding state-related records in the same HED stream.
///
/// This is a sequencing aid, not a layout interpreter: proximity does not
/// prove that a record supplies coordinates, font attributes, or paragraph
/// properties to the following C042 fragment.
class HedTextFlowAnalyzer {
  const HedTextFlowAnalyzer();

  HedTextFlow analyze(HedStream stream) {
    HedC040StateRecord? precedingC040;
    HedC041ExpressionReference? precedingC041;
    HedC019Record? precedingC019;
    HedC01cControlRecord? precedingC01C;
    var recordsSincePreviousText = <int>[];
    var zeroRegionLengthsSincePreviousText = <int>[];
    final fragments = <HedTextFlowFragment>[];

    for (final entry in stream.entries) {
      if (entry is HedZeroRegion) {
        zeroRegionLengthsSincePreviousText.add(entry.length);
        continue;
      }
      if (entry is! HedRecord) continue;
      final record = entry;

      if (record.id == HedC040StateRecord.recordId) {
        precedingC040 = HedC040StateRecord.fromRecord(
          record,
          sourceName: stream.sourceName,
        );
      } else if (record.id == HedC041ExpressionReference.recordId) {
        precedingC041 = HedC041ExpressionReference.fromRecord(
          record,
          sourceName: stream.sourceName,
        );
      } else if (record.id == HedC019Record.recordId) {
        precedingC019 = HedC019Record.fromRecord(
          record,
          sourceName: stream.sourceName,
        );
      } else if (record.id == HedC01cControlRecord.recordId) {
        precedingC01C = HedC01cControlRecord.fromRecord(
          record,
          sourceName: stream.sourceName,
        );
      }

      if (record.id == HedC042TextRecord.recordId) {
        fragments.add(HedTextFlowFragment(
          sourceOffset: record.offset,
          textRecord: HedC042TextRecord.fromRecord(
            record,
            sourceName: stream.sourceName,
          ),
          nearestPrecedingC040: precedingC040,
          nearestPrecedingC041: precedingC041,
          nearestPrecedingC019: precedingC019,
          nearestPrecedingC01C: precedingC01C,
          interveningRecordIds: List.unmodifiable(recordsSincePreviousText),
          interveningZeroRegionLengths:
              List.unmodifiable(zeroRegionLengthsSincePreviousText),
        ));
        recordsSincePreviousText = <int>[];
        zeroRegionLengthsSincePreviousText = <int>[];
      } else {
        recordsSincePreviousText.add(record.id);
      }
    }

    return HedTextFlow(
      sourceName: stream.sourceName,
      fragments: List.unmodifiable(fragments),
    );
  }
}

class HedTextFlow {
  const HedTextFlow({
    required this.sourceName,
    required this.fragments,
  });

  final String sourceName;
  final List<HedTextFlowFragment> fragments;
}

class HedTextFlowFragment {
  const HedTextFlowFragment({
    required this.sourceOffset,
    required this.textRecord,
    required this.nearestPrecedingC040,
    required this.nearestPrecedingC041,
    required this.nearestPrecedingC019,
    required this.nearestPrecedingC01C,
    required this.interveningRecordIds,
    required this.interveningZeroRegionLengths,
  });

  final int sourceOffset;
  final HedC042TextRecord textRecord;
  final HedC040StateRecord? nearestPrecedingC040;
  final HedC041ExpressionReference? nearestPrecedingC041;
  final HedC019Record? nearestPrecedingC019;
  final HedC01cControlRecord? nearestPrecedingC01C;

  /// Record identifiers since the previous C042 in original stream order.
  /// This is deliberately not collapsed into semantic paragraph boundaries.
  final List<int> interveningRecordIds;
  final List<int> interveningZeroRegionLengths;
}
