import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Executes SQL operations through the bundled Microsoft.Data.SqlClient bridge.
class SqlServerBridge {
  const SqlServerBridge();

  Future<Map<String, dynamic>> testConnection({
    required String server,
    required String database,
    required bool integratedSecurity,
    required String user,
    required String password,
  }) => _invoke({
    'operation': 'test',
    'server': server,
    'database': database,
    'integratedSecurity': integratedSecurity,
    'user': user,
    'password': password,
  });

  Future<Map<String, dynamic>> loadTemplate({
    required String server,
    required String database,
    required bool integratedSecurity,
    required String user,
    required String password,
    required int templateId,
  }) => _invoke({
    'operation': 'loadTemplate',
    'server': server,
    'database': database,
    'integratedSecurity': integratedSecurity,
    'user': user,
    'password': password,
    'templateId': templateId,
  });

  Future<Map<String, dynamic>> _invoke(Map<String, Object?> request) async {
    if (!Platform.isWindows) {
      throw const ProcessException('PdfCreator.SqlBridge.exe', [], 'Windows only');
    }
    final executable = await _findExecutable();
    if (executable == null) {
      throw const ProcessException(
        'PdfCreator.SqlBridge.exe',
        [],
        'SQL bridge not found. Build tools/sql_server_bridge/PdfCreator.SqlBridge.csproj.',
      );
    }
    final process = await Process.start(
      executable.path,
      const [],
      workingDirectory: executable.parent.path,
      runInShell: false,
    );
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode(request));
    await process.stdin.close();
    final exitCode = await process.exitCode.timeout(
      const Duration(seconds: 45),
      onTimeout: () {
        process.kill();
        throw TimeoutException('SQL Server operation timed out.');
      },
    );
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    if (exitCode != 0) {
      final safeError = stderr.replaceAll(
        RegExp(r'(password\\s*[:=]\\s*)[^\\s;]+', caseSensitive: false),
        r'$1[redacted]',
      );
      throw StateError(safeError.trim().isEmpty
          ? 'SQL Server bridge exited with code $exitCode.'
          : safeError.trim());
    }
    final decoded = jsonDecode(stdout);
    if (decoded is! Map<String, dynamic> || decoded['ok'] != true) {
      throw const FormatException('SQL Server bridge returned an invalid response.');
    }
    return decoded;
  }

  Future<File?> _findExecutable() async {
    final override = Platform.environment['PDF_CREATOR_SQL_BRIDGE'];
    if (override != null && override.trim().isNotEmpty) {
      final file = File(override.trim());
      if (await file.exists()) return file;
    }
    final appDir = File(Platform.resolvedExecutable).parent;
    final bundled = File(p.join(appDir.path, 'PdfCreator.SqlBridge.exe'));
    if (await bundled.exists()) return bundled;
    final dev = File(p.join(
      Directory.current.path,
      'tools',
      'sql_server_bridge',
      'bin',
      'Release',
      'net10.0-windows',
      'win-x64',
      'publish',
      'PdfCreator.SqlBridge.exe',
    ));
    if (await dev.exists()) return dev;
    return null;
  }
}
