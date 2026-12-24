import 'dart:convert';
import 'dart:typed_data';

import '../binary/binary_format_exception.dart';
import '../binary/byte_cursor.dart';

/// Delphi TPF0 value tags observed in component streams.
enum Tpf0ValueTag {
  nullValue(0), list(1), int8(2), int16(3), int32(4), extended(5),
  string(6), ident(7), falseValue(8), trueValue(9), binary(10), set(11),
  lString(12), nil(13), collection(14), single(15), currency(16), date(17),
  wString(18), int64(19), utf8String(20), uString(21);

  const Tpf0ValueTag(this.code);
  final int code;

  static Tpf0ValueTag fromCode(int code, ByteCursor cursor, int tagOffset) {
    for (final tag in values) {
      if (tag.code == code) return tag;
    }
    throw BinaryFormatException(
      sourceName: cursor.sourceName,
      offset: tagOffset,
      message: 'Unsupported TPF0 value tag 0x\${code.toRadixString(16)}',
    );
  }
}

/// Preserves raw bytes for values whose exact representation matters.
class Tpf0RawValue {
  const Tpf0RawValue(this.tag, this.bytes);
  final Tpf0ValueTag tag;
  final Uint8List bytes;
}

/// ANSI string bytes are preserved because the originating code page is not
/// known. Call [decode] only when the caller knows which encoding to use.
class Tpf0AnsiString {
  const Tpf0AnsiString(this.bytes);
  final Uint8List bytes;

  String decode(Encoding encoding) => encoding.decode(bytes);
}

class Tpf0BinaryValue {
  const Tpf0BinaryValue(this.bytes);
  final Uint8List bytes;
}

class Tpf0SetValue {
  const Tpf0SetValue(this.identifiers);
  final List<String> identifiers;
}

class Tpf0Collection {
  const Tpf0Collection(this.items);
  final List<Map<String, Object?>> items;
}

class Tpf0NilValue {
  const Tpf0NilValue();
}

class Tpf0Object {
  const Tpf0Object({
    required this.className,
    required this.componentName,
    required this.properties,
  });

  final String className;
  final String componentName;
  final Map<String, Object?> properties;
}

/// Generic reader for Delphi TPF0 component/property streams.
///
/// Unknown properties remain available in [Tpf0Object.properties]. The
/// implementation is deliberately conservative: it does not guess an ANSI
/// code page or convert extended-precision values to a potentially lossy
/// numeric representation.
class Tpf0Reader {
  Tpf0Reader(
    List<int> bytes, {
    this.sourceName = '<memory>',
    this.maxDepth = 64,
    this.maxNodes = 100000,
    this.maxValueBytes = 64 * 1024 * 1024,
  }) : _cursor = ByteCursor(bytes, sourceName: sourceName) {
    if (maxDepth < 0 || maxNodes < 1 || maxValueBytes < 0) {
      throw ArgumentError('TPF0 reader limits must be positive');
    }
  }

  final String sourceName;
  final int maxDepth;
  final int maxNodes;
  final int maxValueBytes;
  final ByteCursor _cursor;
  int _nodes = 0;

  int get offset => _cursor.offset;
  int get length => _cursor.length;

  Tpf0Object readObject() {
    final magicOffset = _cursor.offset;
    final magic = _cursor.readBytes(4);
    if (ascii.decode(magic, allowInvalid: true) != 'TPF0') {
      _fail(magicOffset, 'Missing TPF0 stream signature');
    }

    final className = _readShortString();
    final componentName = _readShortString();
    final properties = _readProperties(0);

    // The two available control streams contain one additional vaNull byte
    // after the root property terminator. Accept exactly that known trailer.
    if (_cursor.remaining == 1) {
      final trailerOffset = _cursor.offset;
      if (_cursor.readUint8() != Tpf0ValueTag.nullValue.code) {
        _fail(trailerOffset, 'Unexpected TPF0 stream trailer');
      }
    }
    if (!_cursor.isAtEnd) {
      _fail(_cursor.offset, 'Trailing bytes after root component');
    }

    return Tpf0Object(
      className: className,
      componentName: componentName,
      properties: properties,
    );
  }

  Map<String, Object?> _readProperties(int depth) {
    _checkDepth(depth);
    final result = <String, Object?>{};
    while (true) {
      final nameOffset = _cursor.offset;
      final name = _readShortString();
      if (name.isEmpty) return result;
      if (result.containsKey(name)) {
        _fail(nameOffset, 'Duplicate property name: $name');
      }
      result[name] = _readValue(depth + 1);
    }
  }

  Object? _readValue(int depth) {
    _checkDepth(depth);
    _countNode();
    final tagOffset = _cursor.offset;
    final tag = Tpf0ValueTag.fromCode(_cursor.readUint8(), _cursor, tagOffset);

    switch (tag) {
      case Tpf0ValueTag.nullValue:
        return null;
      case Tpf0ValueTag.list:
        _fail(tagOffset, 'Collection item marker outside a collection');
      case Tpf0ValueTag.int8:
        final value = _cursor.readUint8();
        return value >= 0x80 ? value - 0x100 : value;
      case Tpf0ValueTag.int16:
        final value = _cursor.readUint16LE();
        return value >= 0x8000 ? value - 0x10000 : value;
      case Tpf0ValueTag.int32:
        return _cursor.readInt32LE();
      case Tpf0ValueTag.extended:
        return Tpf0RawValue(tag, _cursor.readBytes(10));
      case Tpf0ValueTag.string:
      case Tpf0ValueTag.ident:
        return _readShortString();
      case Tpf0ValueTag.falseValue:
        return false;
      case Tpf0ValueTag.trueValue:
        return true;
      case Tpf0ValueTag.binary:
        return Tpf0BinaryValue(_readLengthPrefixedBytes());
      case Tpf0ValueTag.set:
        return _readSet(depth + 1);
      case Tpf0ValueTag.lString:
        return Tpf0AnsiString(_readLengthPrefixedBytes());
      case Tpf0ValueTag.nil:
        return const Tpf0NilValue();
      case Tpf0ValueTag.collection:
        return _readCollection(depth + 1);
      case Tpf0ValueTag.single:
        final bytes = _cursor.readBytes(4);
        return ByteData.sublistView(bytes).getFloat32(0, Endian.little);
      case Tpf0ValueTag.currency:
        return _readInt64() / 10000.0;
      case Tpf0ValueTag.date:
        final bytes = _cursor.readBytes(8);
        return ByteData.sublistView(bytes).getFloat64(0, Endian.little);
      case Tpf0ValueTag.wString:
      case Tpf0ValueTag.uString:
        return _readLengthPrefixedWideString();
      case Tpf0ValueTag.int64:
        return _readInt64();
      case Tpf0ValueTag.utf8String:
        return _readLengthPrefixedString(utf8);
    }
  }

  Tpf0Collection _readCollection(int depth) {
    _checkDepth(depth);
    final items = <Map<String, Object?>>[];
    while (true) {
      final markerOffset = _cursor.offset;
      final marker = _cursor.readUint8();
      if (marker == Tpf0ValueTag.nullValue.code) {
        return Tpf0Collection(items);
      }
      if (marker != Tpf0ValueTag.list.code) {
        _fail(markerOffset, 'Expected vaList or vaNull in collection');
      }
      _countNode();
      items.add(_readProperties(depth + 1));
    }
  }

  Tpf0SetValue _readSet(int depth) {
    _checkDepth(depth);
    final identifiers = <String>[];
    while (true) {
      final markerOffset = _cursor.offset;
      final marker = _cursor.readUint8();
      if (marker == Tpf0ValueTag.nullValue.code) {
        return Tpf0SetValue(identifiers);
      }
      if (marker != Tpf0ValueTag.ident.code) {
        _fail(markerOffset, 'Expected vaIdent or vaNull in set value');
      }
      identifiers.add(_readShortString());
    }
  }

  Uint8List _readLengthPrefixedBytes() {
    final lengthOffset = _cursor.offset;
    final valueLength = _cursor.readUint32LE();
    if (valueLength > maxValueBytes) {
      _fail(lengthOffset, 'TPF0 value exceeds configured byte limit');
    }
    return _cursor.readBytes(valueLength);
  }

  String _readLengthPrefixedString(Encoding encoding) =>
      encoding.decode(_readLengthPrefixedBytes(), allowMalformed: false);

  String _readLengthPrefixedWideString() {
    // Delphi stores a UTF-16 code-unit count, not a byte count.
    final lengthOffset = _cursor.offset;
    final codeUnits = _cursor.readUint32LE();
    if (codeUnits > maxValueBytes ~/ 2 ||
        codeUnits > _cursor.remaining ~/ 2) {
      _fail(lengthOffset, 'UTF-16 code-unit count exceeds available data');
    }
    final bytes = _cursor.readBytes(codeUnits * 2);
    return utf16le.decode(bytes, allowMalformed: false);
  }

  String _readShortString() {
    final length = _cursor.readUint8();
    return latin1.decode(_cursor.readBytes(length));
  }

  int _readInt64() {
    final bytes = _cursor.readBytes(8);
    return ByteData.sublistView(bytes).getInt64(0, Endian.little);
  }

  void _checkDepth(int depth) {
    if (depth > maxDepth) {
      _fail(_cursor.offset, 'Maximum TPF0 nesting depth exceeded');
    }
  }

  void _countNode() {
    _nodes++;
    if (_nodes > maxNodes) {
      _fail(_cursor.offset, 'Maximum TPF0 node count exceeded');
    }
  }

  Never _fail(int offset, String message) {
    throw BinaryFormatException(
      sourceName: sourceName,
      offset: offset,
      message: message,
    );
  }
}

const utf16le = _Utf16LeEncoding();

class _Utf16LeEncoding extends Encoding {
  const _Utf16LeEncoding();

  @override
  Converter<List<int>, String> get decoder => const _Utf16LeDecoder();

  @override
  Converter<String, List<int>> get encoder =>
      throw UnsupportedError('UTF-16LE encoder is not used by Tpf0Reader');
}

class _Utf16LeDecoder extends Converter<List<int>, String> {
  const _Utf16LeDecoder();

  @override
  String convert(List<int> input) {
    if (input.length.isOdd) {
      throw const FormatException('UTF-16LE input must contain whole code units');
    }
    final units = List<int>.generate(
      input.length ~/ 2,
      (index) => input[index * 2] | (input[index * 2 + 1] << 8),
      growable: false,
    );
    return String.fromCharCodes(units);
  }
}
