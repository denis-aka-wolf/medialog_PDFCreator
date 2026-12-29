import 'dart:convert';
import 'dart:io';

import 'package:mssql_native/mssql_native.dart' as legacy_sql;

import 'sql_server_bridge.dart';
import 'sql_server_instance_resolver.dart';

/// Windows DPAPI-backed credential protection and SQL Server connectivity.
class DatabaseConnectionService {
  const DatabaseConnectionService();

  Future<String> protectPassword(String password) async {
    if (!Platform.isWindows) {
      throw const DatabaseConnectionException(
        'Secure password storage is currently supported on Windows only.',
      );
    }
    final result = await _powershell(r'''
$ErrorActionPreference = 'Stop'
$utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$plain = [Console]::In.ReadToEnd()
$secure = ConvertTo-SecureString -String $plain -AsPlainText -Force
$secure | ConvertFrom-SecureString
''', password);
    return result.trim();
  }

  Future<String> unprotectPassword(String protectedPassword) async {
    if (protectedPassword.isEmpty) return '';
    if (!Platform.isWindows) {
      throw const DatabaseConnectionException(
        'Secure password storage is currently supported on Windows only.',
      );
    }
    return _powershell(r'''
$ErrorActionPreference = 'Stop'
$utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$encrypted = [Console]::In.ReadToEnd().Trim()
$secure = ConvertTo-SecureString -String $encrypted
$plain = [System.Net.NetworkCredential]::new('', $secure).Password
[Console]::Out.Write($plain)
''', protectedPassword);
  }

  Future<void> testConnection({
    required String server,
    required String database,
    required bool integratedSecurity,
    String user = '',
    String password = '',
    bool encrypt = false,
    bool trustServerCertificate = true,
    bool allowLegacyTlsLogin = false,
  }) async {
    if (server.trim().isEmpty || database.trim().isEmpty) {
      throw const DatabaseConnectionException(
        'Укажи сервер и имя базы данных.',
      );
    }
    if (!integratedSecurity && user.trim().isEmpty) {
      throw const DatabaseConnectionException(
        'Для SQL-аутентификации необходимо указать логин.',
      );
    }
    if (!integratedSecurity && password.isEmpty) {
      throw const DatabaseConnectionException(
        'Для SQL-аутентификации необходимо указать пароль.',
      );
    }
    try {
      final result = await const SqlServerBridge().testConnection(
        server: server.trim(),
        database: database.trim(),
        integratedSecurity: integratedSecurity,
        user: user,
        password: password,
        encrypt: encrypt,
        trustServerCertificate: trustServerCertificate,
      );
      final actualDatabase = result['database']?.toString() ?? '';
      if (actualDatabase.toLowerCase() != database.trim().toLowerCase()) {
        throw DatabaseConnectionException(
          'SQL Server подключил базу "$actualDatabase" вместо "${database.trim()}".',
        );
      }
    } catch (error) {
      if (!allowLegacyTlsLogin || !_isLegacyTlsLoginFailure(error)) rethrow;
      if (encrypt) {
        throw DatabaseConnectionException(
          'Режим совместимости старого TLS login handshake нельзя использовать '
          'при включённом шифровании соединения. Отключи «Шифровать соединение» '
          'или используй современную конфигурацию TLS на SQL Server. Исходная ошибка: $error',
        );
      }
      await _testWithLegacyTls(
        server: server.trim(),
        database: database.trim(),
        integratedSecurity: integratedSecurity,
        user: user,
        password: password,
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

  Future<void> _testWithLegacyTls({
    required String server,
    required String database,
    required bool integratedSecurity,
    required String user,
    required String password,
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
      final rows = await connection.queryRows('SELECT DB_NAME() AS database_name');
      final actualDatabase = rows.isEmpty
          ? ''
          : rows.first['database_name']?.toString() ?? '';
      if (actualDatabase.toLowerCase() != database.toLowerCase()) {
        throw DatabaseConnectionException(
          'SQL Server подключил базу "$actualDatabase" вместо "$database".',
        );
      }
    } catch (legacyError) {
      throw DatabaseConnectionException(
        'Обычное подключение Microsoft.Data.SqlClient завершилось ошибкой SSL/TLS. '
        'Режим совместимости старого SQL Server также не сработал: $legacyError',
      );
    } finally {
      if (connection != null) {
        try { await connection.close(); } catch (_) {}
      }
      if (runtime.isInitialized) {
        try { await runtime.shutdown(); } catch (_) {}
      }
    }
  }

  Future<String> _powershell(String script, String input) async {
    if (!Platform.isWindows) {
      throw const DatabaseConnectionException(
        'Подключение через этот драйвер доступно в Windows-сборке.',
      );
    }
    final process = await Process.start(
      'powershell.exe',
      [
        '-NoLogo', '-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden',
        '-ExecutionPolicy', 'Bypass', '-Command', script,
      ],
      runInShell: false,
    );
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(input);
    await process.stdin.close();
    final exitCode = await process.exitCode.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        process.kill();
        throw const DatabaseConnectionException(
          'Превышено время ожидания ответа PowerShell/SQL Server.',
        );
      },
    );
    final output = await stdoutFuture;
    final error = await stderrFuture;
    if (exitCode != 0) {
      throw DatabaseConnectionException(
        _sanitize(error.isEmpty ? output : error),
      );
    }
    return output;
  }

  String _sanitize(String value) => value
      .replaceAll(RegExp(r'(password\s*=\s*)[^;\s]+', caseSensitive: false), r'$1[скрыто]')
      .trim();
}

class DatabaseConnectionException implements Exception {
  const DatabaseConnectionException(this.message);
  final String message;

  @override
  String toString() => message;
}
