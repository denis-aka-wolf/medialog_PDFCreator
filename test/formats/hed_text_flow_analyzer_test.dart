import 'dart:io';

import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';
import 'package:test/test.dart';

void main() {
  test('retains ordered C040/C019/C01C context for FOOT79 text fragments', () {
    final stream = HedReader(
      File('docs/FOOT79.HED').readAsBytesSync(),
      sourceName: 'FOOT79.HED',
    ).read();

    final flow = const HedTextFlowAnalyzer().analyze(stream);

    expect(flow.fragments, hasLength(5));
    // The first FOOT79 C042 is a standalone leading fragment. The remaining
    // four have the observed C040/C019/C01C sequence immediately beforehand.
    expect(flow.fragments.first.nearestPrecedingC040, isNull);
    expect(flow.fragments.first.nearestPrecedingC019, isNull);
    expect(flow.fragments.first.nearestPrecedingC01C, isNull);
    for (final fragment in flow.fragments.skip(1)) {
      expect(fragment.nearestPrecedingC040, isNotNull);
      expect(fragment.nearestPrecedingC019, isNotNull);
      expect(fragment.nearestPrecedingC01C, isNotNull);
      expect(fragment.interveningZeroRegionLengths, [64]);
    }
    expect(flow.fragments.every((fragment) => fragment.sourceOffset > 0), isTrue);
    expect(flow.fragments.every((fragment) => fragment.textRecord.rawCode >= 0), isTrue);
  });

  test('keeps C041 proximity separate from semantic field resolution', () {
    final stream = HedReader(
      File('docs/T7593.HED').readAsBytesSync(),
      sourceName: 'T7593.HED',
    ).read();

    final flow = const HedTextFlowAnalyzer().analyze(stream);

    expect(flow.fragments, hasLength(291));
    expect(
      flow.fragments.where((item) => item.nearestPrecedingC041 != null),
      isNotEmpty,
    );
    // The analyzer exposes the nearest record only; it does not claim that
    // every C041 is the field value or font/style of the following C042.
    expect(flow.fragments.every((item) => item.textRecord.rawPayload.isNotEmpty), isTrue);
  });

  test('does not combine text fragments across nested stream boundaries', () {
    final root = HedReader(
      File('docs/T7593.HED').readAsBytesSync(),
      sourceName: 'T7593.HED',
    ).read();
    final nested = HedNestedStreamReader().read(
      root.records.firstWhere((record) => record.id == 0xC04B),
      sourceName: root.sourceName,
    );

    final rootFlow = const HedTextFlowAnalyzer().analyze(root);
    final nestedFlow = const HedTextFlowAnalyzer().analyze(nested.stream);

    expect(rootFlow.sourceName, 'T7593.HED');
    expect(nestedFlow.sourceName.toUpperCase(), contains('C04B'));
    expect(rootFlow.fragments.length, 291);
    expect(nestedFlow.fragments, isNotEmpty);
  });
}
