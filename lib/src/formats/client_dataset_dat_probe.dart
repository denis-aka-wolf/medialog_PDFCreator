import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import '../binary/byte_cursor.dart';

class DatPrintableRun {
  const DatPrintableRun({required this.offset, required this.value});
  final int offset;
  final String value;
}

/// Conservative byte-level DAT probe. It does not decode ClientDataSet records.
class ClientDataSetDatProbe {
  const ClientDataSetDatProbe({
    this.minimumHeaderBytes = 16,
    this.minimumStringLength = 3,
    this.maxStringRuns = 10000,
  });

  final int minimumHeaderBytes;
  final int minimumStringLength;
  final int maxStringRuns;

  ClientDataSetDatProbeResult inspect(
    List<int> bytes, {
    String sourceName = '<memory>',
  }) {
    if (minimumHeaderBytes < 1 ||
        minimumStringLength < 1 ||
        maxStringRuns < 1) {
      throw ArgumentError('DAT probe limits must be positive');
    }
    final cursor = ByteCursor(bytes, sourceName: sourceName);
    if (cursor.remaining < minimumHeaderBytes) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: 0,
        message: 'DAT input is shorter than the configured probe header',
      );
    }
    final header = cursor.readBytes(minimumHeaderBytes);
    final runs = <DatPrintableRun>[];
    var runStart = -1;
    final runBytes = <int>[];

    for (var index = minimumHeaderBytes; index < bytes.length; index++) {
      final value = bytes[index];
      if (value >= 0x20 && value <= 0x7e) {
        if (runStart < 0) runStart = index;
        runBytes.add(value);
      } else {
        _finishRun(runs, runStart, runBytes);
        if (runs.length > maxStringRuns) {
          throw BinaryFormatException(
            sourceName: sourceName,
            offset: index,
            message: 'DAT probe exceeded printable-run limit',
          );
        }
        runStart = -1;
        runBytes.clear();
      }
    }
    _finishRun(runs, runStart, runBytes);
    if (runs.length > maxStringRuns) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: bytes.length,
        message: 'DAT probe exceeded printable-run limit',
      );
    }
    return ClientDataSetDatProbeResult(
      fileLength: bytes.length,
      opaqueHeader: header,
      printableRuns: List<DatPrintableRun>.unmodifiable(runs),
    );
  }

  void _finishRun(List<DatPrintableRun> runs, int start, List<int> bytes) {
    if (start >= 0 && bytes.length >= minimumStringLength) {
      runs.add(DatPrintableRun(
        offset: start,
        value: String.fromCharCodes(bytes),
      ));
    }
  }
}

class ClientDataSetDatProbeResult {
  const ClientDataSetDatProbeResult({
    required this.fileLength,
    required this.opaqueHeader,
    required this.printableRuns,
  });
  final int fileLength;
  final Uint8List opaqueHeader;
  final List<DatPrintableRun> printableRuns;

  String get headerHex => opaqueHeader
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join(' ');
}
