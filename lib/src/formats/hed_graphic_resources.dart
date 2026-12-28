import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../binary/binary_format_exception.dart';
import 'hed_reader.dart';

/// Собранный ресурс из повторяющихся top-level chunks C049/C050.
class HedGraphicResource {
  const HedGraphicResource({
    required this.recordId,
    required this.firstOffset,
    required this.chunkCount,
    required this.payload,
    this.pngBytes,
    this.width,
    this.height,
    this.format,
    this.decodeError,
  });

  final int recordId;
  final int firstOffset;
  final int chunkCount;
  final Uint8List payload;
  final Uint8List? pngBytes;
  final int? width;
  final int? height;
  final String? format;
  final String? decodeError;

  bool get hasPreview => pngBytes != null;
}

/// Собирает непрерывные серии C049/C050 по исходному порядку и смещениям.
class HedGraphicResourceReader {
  const HedGraphicResourceReader();

  static const c049 = 0xC049;
  static const c050 = 0xC050;
  static const maxChunkLength = 0xFFFF;

  List<HedGraphicResource> read(HedStream stream) {
    final records = stream.records.toList(growable: false);
    final resources = <HedGraphicResource>[];
    var index = 0;

    while (index < records.length) {
      final first = records[index];
      if (first.id != c049 && first.id != c050) {
        index++;
        continue;
      }

      final id = first.id;
      final chunks = <HedRecord>[first];
      var cursor = index + 1;
      while (cursor < records.length &&
          records[cursor].id == id &&
          records[cursor - 1].payload.length == maxChunkLength &&
          records[cursor - 1].nextOffset == records[cursor].offset) {
        chunks.add(records[cursor]);
        cursor++;
      }

      final totalLength = chunks.fold<int>(0, (sum, chunk) => sum + chunk.payload.length);
      final payload = Uint8List(totalLength);
      var writeOffset = 0;
      for (final chunk in chunks) {
        payload.setRange(writeOffset, writeOffset + chunk.payload.length, chunk.payload);
        writeOffset += chunk.payload.length;
      }

      if (id == c050) {
        try {
          final decoded = _decodeC050(payload, stream.sourceName, first.offset);
          resources.add(HedGraphicResource(
            recordId: id,
            firstOffset: first.offset,
            chunkCount: chunks.length,
            payload: payload,
            pngBytes: decoded.pngBytes,
            width: decoded.width,
            height: decoded.height,
            format: 'WMF / DIB 24-bit BI_RGB',
          ));
        } on BinaryFormatException catch (error) {
          resources.add(HedGraphicResource(
            recordId: id,
            firstOffset: first.offset,
            chunkCount: chunks.length,
            payload: payload,
            format: 'Неизвлечённый ресурс C050',
            decodeError: error.message,
          ));
        }
      } else {
        try {
          final bitmap = _inspectC049(payload, stream.sourceName, first.offset);
          resources.add(HedGraphicResource(
            recordId: id,
            firstOffset: first.offset,
            chunkCount: chunks.length,
            payload: payload,
            width: bitmap.width,
            height: bitmap.height,
            format: 'DIB 32-bit BI_BITFIELDS (без декодирования)',
            decodeError:
                'Заголовок и размер растра проверены. Интерпретация цветовых каналов '
                'и масок C049 пока не восстановлена, поэтому пиксели не преобразуются.',
          ));
        } on BinaryFormatException catch (error) {
          resources.add(HedGraphicResource(
            recordId: id,
            firstOffset: first.offset,
            chunkCount: chunks.length,
            payload: payload,
            format: 'Неизвлечённый ресурс C049',
            decodeError: error.message,
          ));
        }
      }
      index = cursor;
    }

    return List.unmodifiable(resources);
  }

  /// Проверяет наблюдавшуюся структуру C049, не пытаясь угадать маски каналов.
  ///
  /// В образце TEM6777.HED после 40-байтового префикса расположен
  /// 40-байтовый BITMAPINFOHEADER и 32-битный BI_BITFIELDS raster.
  /// Префикс и пиксели сохраняются без изменений.
  _DibInfo _inspectC049(
    Uint8List payload,
    String sourceName,
    int recordOffset,
  ) {
    const prefixLength = 40;
    const dibHeaderLength = 40;
    const dibOffset = prefixLength;
    if (payload.length < prefixLength + dibHeaderLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset,
        message: 'C049 resource is too short for its 40-byte prefix and DIB header',
      );
    }

    final headerSize = _u32(payload, dibOffset);
    final width = _i32(payload, dibOffset + 4);
    final signedHeight = _i32(payload, dibOffset + 8);
    final planes = _u16(payload, dibOffset + 12);
    final bitCount = _u16(payload, dibOffset + 14);
    final compression = _u32(payload, dibOffset + 16);
    final imageSize = _u32(payload, dibOffset + 20);

    if (headerSize != dibHeaderLength ||
        width <= 0 ||
        signedHeight == 0 ||
        signedHeight == -0x80000000 ||
        planes != 1 ||
        bitCount != 32 ||
        compression != 3) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + dibOffset,
        message: 'C049 does not match the observed 40-byte 32-bit BI_BITFIELDS DIB layout',
      );
    }

    final height = signedHeight.abs();
    if (width > 32768 || height > 32768 || width * height > 16777216) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + dibOffset,
        message: 'C049 DIB dimensions exceed the safe inspection limit',
      );
    }

    final pixelLength = width * height * 4;
    if (imageSize != pixelLength ||
        prefixLength + dibHeaderLength + pixelLength != payload.length) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + dibOffset + 20,
        message: 'C049 DIB image size does not match the assembled 32-bit raster',
      );
    }

    return _DibInfo(width: width, height: height);
  }

  _DecodedDib _decodeC050(Uint8List payload, String sourceName, int recordOffset) {
    if (payload.length < 58) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset,
        message: 'C050 resource is too short for its 40-byte prefix and WMF header',
      );
    }

    final declaredWmfLength = _u32(payload, 36);
    if (declaredWmfLength != payload.length - 40) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset,
        message: 'C050 prefix length does not match assembled WMF body',
      );
    }

    final wmf = Uint8List.sublistView(payload, 40);
    final type = _u16(wmf, 0);
    final headerWords = _u16(wmf, 2);
    final version = _u16(wmf, 4);
    final declaredWords = _u32(wmf, 6);
    if (type != 1 || headerWords != 9 || version != 0x0300) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + 40,
        message: 'C050 body does not have the observed WMF memory-metafile header',
      );
    }
    if (declaredWords * 2 != wmf.length) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + 46,
        message: 'WMF mtSize does not match assembled C050 body length',
      );
    }

    var cursor = headerWords * 2;
    _DecodedDib? decoded;
    var sawEof = false;
    while (cursor < wmf.length) {
      if (wmf.length - cursor < 6) {
        throw BinaryFormatException(
          sourceName: sourceName,
          offset: recordOffset + 40 + cursor,
          message: 'Truncated WMF record header',
        );
      }
      final sizeWords = _u32(wmf, cursor);
      final function = _u16(wmf, cursor + 4);
      final sizeBytes = sizeWords * 2;
      if (sizeWords < 3 || sizeBytes > wmf.length - cursor) {
        throw BinaryFormatException(
          sourceName: sourceName,
          offset: recordOffset + 40 + cursor,
          message: 'Invalid WMF record size',
        );
      }

      if (function == 0x0B41) {
        if (decoded != null) {
          throw BinaryFormatException(
            sourceName: sourceName,
            offset: recordOffset + 40 + cursor,
            message: 'Multiple META_DIBSTRETCHBLT records are not supported in one C050 preview',
          );
        }
        decoded = _decodeDibStretchBlt(wmf, cursor, sizeBytes, sourceName, recordOffset + 40);
      }

      cursor += sizeBytes;
      if (function == 0x0000) {
        sawEof = true;
        break;
      }
    }

    if (!sawEof || cursor != wmf.length) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + 40 + cursor,
        message: 'WMF stream has no terminal META_EOF at the exact end',
      );
    }
    if (decoded == null) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: recordOffset + 40,
        message: 'WMF contains no supported META_DIBSTRETCHBLT image',
      );
    }
    return decoded;
  }

  _DecodedDib _decodeDibStretchBlt(
    Uint8List wmf,
    int recordOffset,
    int recordLength,
    String sourceName,
    int absoluteWmfOffset,
  ) {
    const dibOffsetInRecord = 26;
    if (recordLength < dibOffsetInRecord + 40) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: absoluteWmfOffset + recordOffset,
        message: 'META_DIBSTRETCHBLT is too short for BITMAPINFOHEADER',
      );
    }
    final dibOffset = recordOffset + dibOffsetInRecord;
    final headerSize = _u32(wmf, dibOffset);
    final width = _i32(wmf, dibOffset + 4);
    final signedHeight = _i32(wmf, dibOffset + 8);
    final planes = _u16(wmf, dibOffset + 12);
    final bitCount = _u16(wmf, dibOffset + 14);
    final compression = _u32(wmf, dibOffset + 16);
    final imageSize = _u32(wmf, dibOffset + 20);

    if (headerSize != 40 ||
        width <= 0 ||
        signedHeight == 0 ||
        signedHeight == -0x80000000 ||
        planes != 1 ||
        bitCount != 24 ||
        compression != 0) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: absoluteWmfOffset + dibOffset,
        message: 'Only 40-byte 24-bit BI_RGB DIB images are supported in C050',
      );
    }

    final height = signedHeight.abs();
    if (width > 32768 || height > 32768 || width * height > 16777216) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: absoluteWmfOffset + dibOffset,
        message: 'DIB dimensions exceed the safe preview limit',
      );
    }
    final stride = ((width * 3 + 3) ~/ 4) * 4;
    final pixelLength = stride * height;
    if (imageSize != 0 && imageSize != pixelLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: absoluteWmfOffset + dibOffset + 20,
        message: 'DIB biSizeImage does not match calculated row-aligned size',
      );
    }
    final pixelOffset = dibOffset + headerSize;
    if (pixelOffset + pixelLength != recordOffset + recordLength) {
      throw BinaryFormatException(
        sourceName: sourceName,
        offset: absoluteWmfOffset + pixelOffset,
        message: 'DIB pixel bytes do not exactly fill META_DIBSTRETCHBLT record',
      );
    }

    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      final sourceY = signedHeight > 0 ? height - 1 - y : y;
      final row = pixelOffset + sourceY * stride;
      for (var x = 0; x < width; x++) {
        final pixel = row + x * 3;
        image.setPixelRgb(x, y, wmf[pixel + 2], wmf[pixel + 1], wmf[pixel]);
      }
    }

    return _DecodedDib(
      pngBytes: Uint8List.fromList(img.encodePng(image)),
      width: width,
      height: height,
    );
  }

  int _u16(Uint8List bytes, int offset) =>
      bytes[offset] | (bytes[offset + 1] << 8);

  int _u32(Uint8List bytes, int offset) =>
      bytes[offset] |
      (bytes[offset + 1] << 8) |
      (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24);

  int _i32(Uint8List bytes, int offset) {
    final value = _u32(bytes, offset);
    return value >= 0x80000000 ? value - 0x100000000 : value;
  }
}

class _DibInfo {
  const _DibInfo({required this.width, required this.height});
  final int width;
  final int height;
}

class _DecodedDib {
  const _DecodedDib({required this.pngBytes, required this.width, required this.height});
  final Uint8List pngBytes;
  final int width;
  final int height;
}
