import 'dart:async';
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
    bool encrypt = false,
    bool trustServerCertificate = true,
    bool useManagedNetworkingOnWindows = false,
  }) => _invoke({
    'operation': 'test',
    'server': server,
    'database': database,
    'integratedSecurity': integratedSecurity,
    'user': user,
    'password': password,
    'encrypt': encrypt,
    'trustServerCertificate': trustServerCertificate,
    'useManagedNetworkingOnWindows': useManagedNetworkingOnWindows,
  });

  Future<List<Map<String, dynamic>>> listTemplates({
    required String server,
    required String database,
    required bool integratedSecurity,
    required String user,
    required String password,
    required int parentId,
    bool encrypt = false,
    bool trustServerCertificate = true,
    bool useManagedNetworkingOnWindows = false,
  }) async {
    final result = await _invoke({
      'operation': 'listTemplates',
      'server': server,
      'database': database,
      'integratedSecurity': integratedSecurity,
      'user': user,
      'password': password,
      'encrypt': encrypt,
      'trustServerCertificate': trustServerCertificate,
      'parentId': parentId,
      'useManagedNetworkingOnWindows': useManagedNetworkingOnWindows,
    });
    return (result['templates'] as List? ?? const [])
        .whereType<Map<Object?, Object?>>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> loadTemplate({
    required String server,
    required String database,
    required bool integratedSecurity,
    required String user,
    required String password,
    required int templateId,
    bool encrypt = false,
    bool trustServerCertificate = true,
    bool useManagedNetworkingOnWindows = false,
  }) => _invoke({
    'operation': 'loadTemplate',
    'server': server,
    'database': database,
    'integratedSecurity': integratedSecurity,
    'user': user,
    'password': password,
    'encrypt': encrypt,
    'trustServerCertificate': trustServerCertificate,
    'templateId': templateId,
    'useManagedNetworkingOnWindows': useManagedNetworkingOnWindows,
  });

  Future<Map<String, dynamic>> renderHed({
    required String sourcePath,
    required String outputPath,
    int printMode = 0,
    String printerName = 'Microsoft Print to PDF',
  }) => _invoke({
    'operation': 'renderHed',
    'sourcePath': sourcePath,
    'outputPath': outputPath,
    'printMode': printMode,
    'printerName': printerName,
  }, timeout: const Duration(minutes: 4));

  Future<Map<String, dynamic>> _invoke(
    Map<String, Object?> request, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('SQL Server bridge is available on Windows only.');
    }
    final executable = await _findExecutable();
    if (executable == null) {
      throw StateError(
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
      timeout,
      onTimeout: () {
        process.kill();
        throw TimeoutException('SQL Server operation timed out.');
      },
    );
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    if (exitCode != 0) {
      final safeError = stderr.replaceAll(
        RegExp(r'(password\s*[:=]\s*)[^\s;]+', caseSensitive: false),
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

    // Release layout: the bridge is copied beside the Flutter executable.
    final appDirectory = File(Platform.resolvedExecutable).parent;
    final bundled = File(p.join(appDirectory.path, 'PdfCreator.SqlBridge.exe'));
    if (await bundled.exists()) return bundled;

    // Development layout: flutter run keeps the bridge in the project's
    // deterministic dotnet publish directory. Search the working directory
    // and executable ancestors so IDE launch working-directory choices do not
    // affect bridge loading.
    final roots = <String>{};
    var directory = Directory.current.absolute;
    for (var depth = 0; depth < 8; depth++) {
      roots.add(directory.path);
      final parent = directory.parent;
      if (parent.path == directory.path) break;
      directory = parent;
    }
    directory = appDirectory.absolute;
    for (var depth = 0; depth < 8; depth++) {
      roots.add(directory.path);
      final parent = directory.parent;
      if (parent.path == directory.path) break;
      directory = parent;
    }

    for (final root in roots) {
      final candidate = File(p.join(
        root,
        'tools',
        'sql_server_bridge',
        'bin',
        'Release',
        'net10.0-windows',
        'win-x86',
        'publish',
        'PdfCreator.SqlBridge.exe',
      ));
      if (await candidate.exists()) return candidate;
    }
    return null;
  }
}
