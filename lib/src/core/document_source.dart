/// Identifies a document source independently from its physical storage name.
///
/// The wire format is intentionally based on a stable type discriminator and
/// database identifier. A resolver may later use the record metadata to locate
/// the physical template and its resources.
enum DocumentSourceType {
  template('TEMPLATE');

  const DocumentSourceType(this.wireValue);

  final String wireValue;

  static DocumentSourceType parse(Object? value) {
    for (final type in values) {
      if (type.wireValue == value) return type;
    }
    throw FormatException('Unsupported document source type: $value');
  }
}

class DocumentSourceRef {
  const DocumentSourceRef({
    required this.type,
    required this.id,
  }) : assert(id > 0, 'Document source id must be positive');

  const DocumentSourceRef.template(int id)
      : this(type: DocumentSourceType.template, id: id);

  final DocumentSourceType type;
  final int id;

  Map<String, Object?> toJson() => <String, Object?>{
        'type': type.wireValue,
        'id': id,
      };

  factory DocumentSourceRef.fromJson(Map<String, Object?> json) {
    final rawId = json['id'];
    if (rawId is! int || rawId <= 0) {
      throw const FormatException(
        'Document source id must be a positive integer',
      );
    }
    return DocumentSourceRef(
      type: DocumentSourceType.parse(json['type']),
      id: rawId,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DocumentSourceRef && other.type == type && other.id == id;

  @override
  int get hashCode => Object.hash(type, id);

  @override
  String toString() => '${type.wireValue}:$id';
}
