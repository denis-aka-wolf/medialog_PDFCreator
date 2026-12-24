class BinaryFormatException implements Exception {
  const BinaryFormatException({
    required this.message,
    required this.offset,
    required this.sourceName,
  });

  final String message;
  final int offset;
  final String sourceName;

  @override
  String toString() =>
      'BinaryFormatException(' + sourceName + ' @ 0x' +
      offset.toRadixString(16) + '): ' + message;
}
