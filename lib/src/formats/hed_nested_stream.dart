import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Decodes the nested record stream carried by C04B and C04D.
///
/// Observed payload layout:
/// DWORD inner_stream_length, followed by exactly that many bytes of HED
/// records. The inner stream is parsed with an independent bounded reader.
class HedNestedStream {
  const HedNestedStream({
    required this.wrapper,
    required this.declaredLength,
    required this.stream,
  });

  final HedRecord wrapper;
  final int declaredLength;
  final HedStream stream;
}

/// Structural decoder for the C04B/C04D nested-stream wrappers.
class HedNestedStreamReader {
  const HedNestedStreamReader();

  HedNestedStream read(HedRecord wrapper, {String sourceName = '<memory>'}) {
    if (wrapper.id != 0xC04B && wrapper.id != 0xC04D) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: wrapper.offset,
        message: 'Expected C04B or C04D nested-stream wrapper, got 0x${wrapper.id.toRadixString(16).padLeft(4, '0')}',
      );
    }

    if (wrapper.payload.length < 4) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: wrapper.payloadOffset,
        message: 'Nested-stream wrapper is shorter than its four-byte length prefix',
      );
    }

    final bytes = wrapper.payload;
    final declaredLength = bytes[0] |
        (bytes[1] << 8) |
        (bytes[2] << 16) |
        (bytes[3] << 24);
    final actualLength = bytes.length - 4;

    if (declaredLength != actualLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: wrapper.payloadOffset,
        message: 'Nested stream declares $declaredLength byte(s), wrapper contains $actualLength',
      );
    }

    final nestedBytes = Uint8List.fromList(bytes.sublist(4));
    final wrapperId = wrapper.id.toRadixString(16).padLeft(4, '0');
    final nestedSource = '$sourceName/$wrapperId@0x${wrapper.offset.toRadixString(16)}';
    final stream = HedReader(nestedBytes, sourceName: nestedSource).read();

    return HedNestedStream(
      wrapper: wrapper,
      declaredLength: declaredLength,
      stream: stream,
    );
  }
}
