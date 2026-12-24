import 'package:medialog_pdf_creator/src/binary/byte_cursor.dart';
import 'package:medialog_pdf_creator/src/binary/binary_format_exception.dart';
import 'package:test/test.dart';

void main() {
  group('ByteCursor', () {
    test('reads little-endian integer primitives', () {
      final cursor = ByteCursor([0x34, 0x12, 0x78, 0x56, 0x34, 0x12]);

      expect(cursor.readUint16LE(), 0x1234);
      expect(cursor.readUint32LE(), 0x12345678);
      expect(cursor.isAtEnd, isTrue);
    });

    test('reads signed 32-bit values', () {
      final cursor = ByteCursor([0xff, 0xff, 0xff, 0xff]);
      expect(cursor.readInt32LE(), -1);
    });

    test('does not read beyond the buffer', () {
      final cursor = ByteCursor([0x01], sourceName: 'fixture.req');

      expect(
        () => cursor.readUint16LE(),
        throwsA(isA<BinaryFormatException>()),
      );
      expect(cursor.offset, 0);
    });

    test('reads byte arrays and null-terminated data', () {
      final cursor = ByteCursor([1, 2, 0x41, 0x42, 0]);
      expect(cursor.readBytes(2), [1, 2]);
      expect(cursor.readNullTerminatedBytes(), [0x41, 0x42]);
      expect(cursor.isAtEnd, isTrue);
    });

    test('reports missing terminators', () {
      final cursor = ByteCursor([0x41, 0x42], sourceName: 'bad.req');
      expect(
        () => cursor.readNullTerminatedBytes(),
        throwsA(isA<BinaryFormatException>()),
      );
    });
  });
}
