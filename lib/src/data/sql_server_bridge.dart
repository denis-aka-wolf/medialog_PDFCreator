import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:mssql_native/mssql_native.dart' as legacy_sql;

import 'sql_server_instance_resolver.dart';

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
  }) => _invoke({
    'operation': 'test',
    'server': server,
    'database': database,
    'integratedSecurity': integratedSecurity,
    'user': user,
    'password': password,
    'encrypt': encrypt,
    'trustServerCertificate': trustServerCertificate,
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
    bool allowLegacyTlsLogin = false,
  }) async {
    try {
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
      });
      return (result['templates'] as List? ?? const [])
          .whereType<Map<Object?, Object?>>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (error) {
      if (!allowLegacyTlsLogin || !_isLegacyTlsLoginFailure(error)) rethrow;
      if (encrypt) {
        throw StateError(
          'Режим совместимости старого TLS login handshake нельзя использовать '
          'при включённом шифровании соединения. Исходная ошибка: $error',
        );
      }
      final runtime = legacy_sql.MssqlRuntime.instance;
      legacy_sql.MssqlConnection? connection;
      try {
        await runtime.initialize(allowLegacyTlsLogin: true);
        final endpoint = await SqlServerInstanceResolver.resolve(server);
        connection = integratedSecurity
            ? await legacy_sql.MssqlConnection.connectIntegrated(
                host: endpoint.host, port: endpoint.port, database: database,
                applicationName: 'PDF Creator template catalog (legacy TLS)',
              )
            : await legacy_sql.MssqlConnection.connect(
                host: endpoint.host, port: endpoint.port, database: database,
                username: user, password: password,
                applicationName: 'PDF Creator template catalog (legacy TLS)',
              );
        final rows = await connection.queryRows(
          'SELECT [TEMPLATE_ID], [Descriptor], [FileName], [Type], [N_ORDER], '
          '[IS_GROUP], [PRT_MODE], [TABLENAME], [LOC_REQ_ID], '
          '[MOTCONSU_FLDR_TYPES_ID], [VIRTUAL_DISKS_ID], [TEMPLATE_PARENT_ID] '
          'FROM [TEMPLATE] WHERE [TEMPLATE_PARENT_ID] = @parentId '
          'ORDER BY [N_ORDER], [TEMPLATE_ID]',
          parameters: {'parentId': parentId},
        );
        return rows.map((row) => Map<String, dynamic>.from(row)).toList(growable: false);
      } finally {
        if (connection != null) {
          try { await connection.close(); } catch (_) {}
        }
        if (runtime.isInitialized) {
          try { await runtime.shutdown(); } catch (_) {}
        }
      }
    }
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
    bool allowLegacyTlsLogin = false,
  }) async {
    try {
      return await _invoke({
        'operation': 'loadTemplate',
        'server': server,
        'database': database,
        'integratedSecurity': integratedSecurity,
        'user': user,
        'password': password,
        'encrypt': encrypt,
        'trustServerCertificate': trustServerCertificate,
        'templateId': templateId,
      });
    } catch (error) {
      if (!allowLegacyTlsLogin || !_isLegacyTlsLoginFailure(error)) rethrow;
      if (encrypt) {
        throw StateError(
          'Режим совместимости старого TLS login handshake нельзя использовать '
          'при включённом шифровании соединения. Отключи «Шифровать соединение» '
          'или используй современную конфигурацию TLS на SQL Server. Исходная ошибка: $error',
        );
      }
      return _loadTemplateWithLegacyTls(
        server: server,
        database: database,
        integratedSecurity: integratedSecurity,
        user: user,
        password: password,
        templateId: templateId,
      );
    }
  }

  bool _isLegacyTlsLoginFailure(Object error) {
    final message = error.toString().toLowerCase();
    final sslFailure = message.contains('ssl provider') ||
        message.contains('поставщик ssl');
    final resetDuringLogin = message.contains('win32exception (233)') ||
        message.contains('error number: 233') ||
        message.contains('error number: 10054') ||
        message.contains('10054');
    return sslFailure && resetDuringLogin;
  }

  Future<Map<String, dynamic>> _loadTemplateWithLegacyTls({
    required String server,
    required String database,
    required bool integratedSecurity,
    required String user,
    required String password,
    required int templateId,
  }) async {
    final runtime = legacy_sql.MssqlRuntime.instance;
    legacy_sql.MssqlConnection? connection;
    try {
      await runtime.initialize(allowLegacyTlsLogin: true);
      final endpoint = await SqlServerInstanceResolver.resolve(server);
      connection = integratedSecurity
          ? await legacy_sql.MssqlConnection.connectIntegrated(
              host: endpoint.host,
              port: endpoint.port,
              database: database,
              applicationName: 'PDF Creator (legacy TLS login)',
            )
          : await legacy_sql.MssqlConnection.connect(
              host: endpoint.host,
              port: endpoint.port,
              database: database,
              username: user,
              password: password,
              applicationName: 'PDF Creator (legacy TLS login)',
            );
      final rows = await connection.queryRows(
        // Match the native single-template load path: fetch the complete row.
        'SELECT * FROM [TEMPLATE] WHERE [TEMPLATE_ID] = @templateId',
        parameters: {'templateId': templateId},
      );
      if (rows.isEmpty) {
        throw StateError('TEMPLATE_ID=$templateId was not found.');
      }
      final template = Map<String, dynamic>.from(rows.first);
      Map<String, dynamic>? disk;
      final diskId = template['VIRTUAL_DISKS_ID'];
      if (diskId != null) {
        final diskRows = await connection.queryRows(
          'SELECT [VIRTUAL_DISKS_ID], [PHYSICAL_PATH] FROM [VIRTUAL_DISKS] '
          'WHERE [VIRTUAL_DISKS_ID] = @diskId',
          parameters: {'diskId': diskId},
        );
        if (diskRows.isNotEmpty) {
          disk = Map<String, dynamic>.from(diskRows.first);
        }
      }
      return {'ok': true, 'template': template, 'disk': disk};
    } finally {
      if (connection != null) {
        try { await connection.close(); } catch (_) {}
      }
      if (runtime.isInitialized) {
        try { await runtime.shutdown(); } catch (_) {}
      }
    }
  }

  Future<Map<String, dynamic>> _invoke(Map<String, Object?> request) async {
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
        'win-x64',
        'publish',
        'PdfCreator.SqlBridge.exe',
      ));
      if (await candidate.exists()) return candidate;
    }
    return null;
  }
}
