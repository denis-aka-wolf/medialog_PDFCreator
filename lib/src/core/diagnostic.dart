enum DiagnosticSeverity { info, warning, error, fatal }

class Diagnostic {
  const Diagnostic({
    required this.code,
    required this.message,
    required this.severity,
    this.source,
    this.details = const <String, Object?>{},
  });

  final String code;
  final String message;
  final DiagnosticSeverity severity;
  final String? source;
  final Map<String, Object?> details;

  @override
  String toString() => '${severity.name.toUpperCase()} $code: $message';
}
