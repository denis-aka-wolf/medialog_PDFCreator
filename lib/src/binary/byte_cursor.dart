import 'dart:typed_data';

import 'binary_format_exception.dart';

/// Bounds-checked cursor for little-endian binary formats.
///
/// This class deliberately does not assume a string encoding or a particular
/// Delphi serialization grammar. Format-specific readers must make those
/// decisions explicitly.
class ByteCursor {
  ByteCursor(
    List<int> bytes, {
    this.sourceName = '<memory>',
    int offset = 0,
  })  : _bytes = Uint8List.fromList(bytes),
        _offset = offset {
    if (offset < 0 || offset > _bytes.length) {
      throw RangeError.range(offset, 0, _bytes.length, 'offset');
    }
  }

  final Uint8List _bytes;
  final String sourceName;
  int _offset;

  int get offset => _offset;
  int get length => _bytes.length;
  int get remaining => length - offset;
  bool get isAtEnd => offset == length;

  void requireBytes(int count) {
    if (count < 0) {
      throw ArgumentError.value(count, 'count', 'Must not be negative');
    }
    if (count > remaining) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: offset,
        message: 'Unexpected end of input: need ' + count.toString() +
            ' byte(s), only ' + remaining.toString() + ' remain',
      );
    }
  }

  int readUint8() {
    requireBytes(1);
    return _bytes[_offset++];
  }

  int readUint16LE() {
    requireBytes(2);
    final value = ByteData.sublistView(_bytes, _offset, _offset + 2)
        .getUint16(0, Endian.little);
    _offset += 2;
    return value;
  }

  int readUint32LE() {
    requireBytes(4);
    final value = ByteData.sublistView(_bytes, _offset, _offset + 4)
        .getUint32(0, Endian.little);
    _offset += 4;
    return value;
  }

  int readInt32LE() {
    requireBytes(4);
    final value = ByteData.sublistView(_bytes, _offset, _offset + 4)
        .getInt32(0, Endian.little);
    _offset += 4;
    return value;
  }

  Uint8List readBytes(int count) {
    requireBytes(count);
    final result = Uint8List.fromList(_bytes.sublist(_offset, _offset + count));
    _offset += count;
    return result;
  }

  void skip(int count) {
    requireBytes(count);
    _offset += count;
  }

  void seek(int newOffset) {
    if (newOffset < 0 || newOffset > length) {
      throw RangeError.range(newOffset, 0, length, 'newOffset');
    }
    _offset = newOffset;
  }

  /// Reads bytes up to (but not including) a zero terminator.
  ///
  /// The terminator is consumed. The caller chooses how to decode the result.
  Uint8List readNullTerminatedBytes({int? maxBytes}) {
    if (maxBytes != null && maxBytes < 0) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'Must not be negative');
    }
    final start = _offset;
    final limit = maxBytes == null
        ? length
        : (start + maxBytes < length ? start + maxBytes : length);

    while (_offset < limit && _bytes[_offset] != 0) {
      _offset++;
    }

    if (_offset >= limit) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: start,
        message: 'Null terminator not found within allowed range',
      );
    }

    final result = Uint8List.fromList(_bytes.sublist(start, _offset));
    _offset++;
    return result;
  }
}
