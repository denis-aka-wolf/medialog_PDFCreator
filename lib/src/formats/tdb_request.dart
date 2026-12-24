import '../binary/binary_format_exception.dart';
import 'tdb_request_envelope.dart';
import 'tpf0_reader.dart';

/// Typed view of the query sections in a TDBRequest component.
///
/// Original property maps are retained so fields not yet understood by the
/// mapper are not discarded.
class TDbRequest {
  const TDbRequest({
    required this.className,
    required this.componentName,
    required this.select,
    required this.from,
    required this.where,
    required this.group,
    required this.order,
    required this.params,
    required this.properties,
  });

  final String className;
  final String componentName;
  final List<Map<String, Object?>> select;
  final List<Map<String, Object?>> from;
  final List<Map<String, Object?>> where;
  final List<Map<String, Object?>> group;
  final List<Map<String, Object?>> order;
  final Object? params;
  final Map<String, Object?> properties;

  bool? get compiled => properties['Compiled'] as bool?;
  bool? get autoJoin => properties['AutoJoin'] as bool?;
  String? get sql => properties['SQL'] as String?;
  String? get compiledSql => properties['CompiledSQL'] as String?;

  factory TDbRequest.fromComponent(Tpf0Object component) {
    if (component.className != 'TDBRequest') {
      throw BinaryFormatException(
        sourceName: '<TPF0 component>',
        offset: 4,
        message: 'Expected TDBRequest component, got \${component.className}',
      );
    }

    return TDbRequest(
      className: component.className,
      componentName: component.componentName,
      select: _collection(component.properties, 'Select'),
      from: _collection(component.properties, 'From'),
      where: _collection(component.properties, 'Where'),
      group: _collection(component.properties, 'Group'),
      order: _collection(component.properties, 'Order'),
      params: component.properties['Params'],
      properties: Map<String, Object?>.unmodifiable(component.properties),
    );
  }

  static List<Map<String, Object?>> _collection(
    Map<String, Object?> properties,
    String name,
  ) {
    final value = properties[name];
    if (value == null) return const [];
    if (value is! Tpf0Collection) {
      throw BinaryFormatException(
        sourceName: '<TPF0 component>',
        offset: 0,
        message: 'Property $name must be a TPF0 collection',
      );
    }
    return List<Map<String, Object?>>.unmodifiable(value.items);
  }
}

/// Complete reader for the observed TDBREQUEST envelope + TPF0 payload.
class TDbRequestReader {
  const TDbRequestReader();

  TDbRequest read(List<int> bytes, {String sourceName = '<memory>'}) {
    final envelope = TDbRequestEnvelope.parse(
      bytes,
      sourceName: sourceName,
    );
    final component = Tpf0Reader(
      envelope.payload,
      sourceName: '$sourceName#TPF0',
    ).readObject();
    return TDbRequest.fromComponent(component);
  }
}
