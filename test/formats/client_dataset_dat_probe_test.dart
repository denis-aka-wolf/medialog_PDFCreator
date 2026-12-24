import 'dart:convert';
import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/client_dataset_dat_probe.dart';
import 'package:test/test.dart';

void main() {
  test('probes known DAT bytes without guessing header semantics', () {
    final encoded = File('test/fixtures/sample-dataset.dat.base64')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s'), '');
    final result = const ClientDataSetDatProbe().inspect(
      base64.decode(encoded),
      sourceName: 'sample-dataset.dat',
    );
    expect(result.fileLength, 1207);
    expect(result.headerHex, '96 19 e0 bd 01 00 00 00 18 00 00 00 35 00 00 00');
    expect(
      result.printableRuns.map((run) => run.value),
      containsAll(['SHOW', 'FILTER_ID', 'GROUP_ID', 'FILTER_LIST', 'DATA_SUBSET_CODE']),
    );
    expect(result.printableRuns.first.offset, 25);
  });

  test('rejects inputs shorter than the probe header', () {
    expect(
      () => const ClientDataSetDatProbe().inspect([1, 2, 3]),
      throwsA(isA<Exception>()),
    );
  });
}
