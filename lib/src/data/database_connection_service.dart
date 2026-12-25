import 'dart:convert';
import 'dart:io';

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
    final payload = jsonEncode({
      'server': server.trim(),
      'database': database.trim(),
      'integratedSecurity': integratedSecurity,
      'user': user,
      'password': password,
    });
    final result = await _powershell(r'''
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$payload = ConvertFrom-Json -InputObject ([Console]::In.ReadToEnd())
$builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
$builder['Data Source'] = [string]$payload.server
$builder['Initial Catalog'] = [string]$payload.database
$builder['Application Name'] = 'PDF document renderer'
$builder['Connect Timeout'] = 10
if ([bool]$payload.integratedSecurity) {
  $builder['Integrated Security'] = $true
} else {
  $builder['User ID'] = [string]$payload.user
  $builder['Password'] = [string]$payload.password
}
$connection = New-Object System.Data.SqlClient.SqlConnection -ArgumentList $builder.ConnectionString
try {
  $connection.Open()
  $command = $connection.CreateCommand()
  $command.CommandText = 'SELECT DB_NAME()'
  $actualDatabase = [string]$command.ExecuteScalar()
  [Console]::Out.Write(('CONNECTED:' + $connection.DataSource + '|' + $actualDatabase))
} finally {
  $connection.Dispose()
}
''', payload);
    if (!result.startsWith('CONNECTED:')) {
      throw DatabaseConnectionException(
        result.trim().isEmpty ? 'SQL Server не подтвердил подключение.' : result.trim(),
      );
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
