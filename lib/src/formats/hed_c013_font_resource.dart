import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Exact serialized C013 resource shape observed in H5KRNL32 and real HED
/// samples: index:u16, five WORD values, marker:u8, resource block[40].
///
/// The five WORD values and marker are intentionally not assigned font-size,
/// weight, charset, or flag semantics. The resource block is retained intact.
class HedC013FontResource {
  HedC013FontResource._({
    required this.index,
    required this.parameters,
    required this.marker,
    required this.resourceBlock,
    required this.rawPayload,
  });

  static const recordId = 0xC013;
  static const payloadLength = 53;
  static const resourceBlockLength = 40;

  final int index;
  final List<int> parameters;
  final int marker;
  final Uint8List resourceBlock;
  final Uint8List rawPayload;

  /// Printable ASCII runs are exposed only as byte-level observations.
  /// They are not automatically treated as a font name or resource identity.
  List<String> get printableAsciiRuns {
    final runs = <String>[];
    final current = <int>[];
    for (final byte in resourceBlock) {
      if (byte >= 0x20 && byte <= 0x7E) {
        current.add(byte);
      } else {
        if (current.length >= 2) runs.add(String.fromCharCodes(current));
        current.clear();
      }
    }
    if (current.length >= 2) runs.add(String.fromCharCodes(current));
    return List.unmodifiable(runs);
  }

  factory HedC013FontResource.fromRecord(
    HedRecord record, {
    String sourceName = '<memory>',
  }) {
    if (record.id != recordId) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Expected C013 record, got 0x${record.id.toRadixString(16).padLeft(4, '0')}',
      );
    }
    if (record.payload.length != payloadLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: record.offset,
        message: 'Observed C013 payload must be exactly $payloadLength bytes, got ${record.payload.length}',
      );
    }

    final data = record.payload;
    int wordAt(int offset) => data[offset] | (data[offset + 1] << 8);
    return HedC013FontResource._(
      index: wordAt(0),
      parameters: List.unmodifiable(
        List<int>.generate(5, (index) => wordAt(2 + index * 2)),
      ),
      marker: data[12],
      resourceBlock: Uint8List.fromList(data.sublist(13, 53)),
      rawPayload: Uint8List.fromList(data),
    );
  }
}
