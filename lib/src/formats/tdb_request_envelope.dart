import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import '../binary/byte_cursor.dart';

/// Parsed outer wrapper observed in Automedi REQ and R<ID> resources.
///
/// The 3-byte prefix and 2-byte marker are preserved as opaque values. Their
/// complete semantics have not yet been established. The payload is a Delphi
/// component stream and is not decoded by this class.
class TDbRequestEnvelope {
  const TDbRequestEnvelope({
    required this.prefix,
    required this.signature,
    required this.marker,
    required this.payload,
  });

  static const expectedSignature = 'TDBREQUEST';
  static const expectedPayloadMagic = 'TPF0';

  final Uint8List prefix;
  final String signature;
  final Uint8List marker;
  final Uint8List payload;

  static TDbRequestEnvelope parse(
    List<int> bytes, {
    String sourceName = '<memory>',
  }) {
    final cursor = ByteCursor(bytes, sourceName: sourceName);

    final prefix = cursor.readBytes(3);
    if (prefix[0] != 0xff ||
        prefix[1] != expectedSignature.length ||
        prefix[2] != 0) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: 0,
        message: 'Unrecognized TDBREQUEST envelope prefix',
      );
    }

    final signatureBytes = cursor.readBytes(prefix[1]);
    final signature = String.fromCharCodes(signatureBytes);
    if (signature != expectedSignature) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: 3,
        message: 'Unexpected resource signature: ' + signature,
      );
    }

    final terminator = cursor.readUint8();
    if (terminator != 0) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: cursor.offset - 1,
        message: 'Resource signature is not null-terminated',
      );
    }

    final marker = cursor.readBytes(2);
    final payloadLength = cursor.readUint32LE();
    if (payloadLength != cursor.remaining) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: cursor.offset - 4,
        message: 'Declared payload length ' + payloadLength.toString() +
            ' does not match remaining byte count ' +
            cursor.remaining.toString(),
      );
    }

    final payload = cursor.readBytes(payloadLength);
    if (payload.length < expectedPayloadMagic.length ||
        payload[0] != 0x54 ||
        payload[1] != 0x50 ||
        payload[2] != 0x46 ||
        payload[3] != 0x30) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: cursor.offset - payload.length,
        message: 'TDBREQUEST payload does not begin with TPF0',
      );
    }

    return TDbRequestEnvelope(
      prefix: prefix,
      signature: signature,
      marker: marker,
      payload: payload,
    );
  }
}
