import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Connection settings discovered from the existing installation files.
/// Password is intentionally excluded from toString() and diagnostics.
class MedialogInstallConfig {
  const MedialogInstallConfig({
    required this.installDirectory,
    required this.dbAccessFile,
    required this.server,
    required this.database,
    required this.user,
    required this.password,
    required this.integratedSecurity,
    required this.useRichLetters,
  });

  final String installDirectory;
  final String dbAccessFile;
  final String server;
  final String database;
  final String user;
  final String password;
  final bool integratedSecurity;
  final bool? useRichLetters;

  static Future<MedialogInstallConfig> discover({
    String? explicitDirectory,
    String? explicitDbAccessFile,
    Map<String, String>? environment,
    String? workingDirectory,
  }) async {
    final env = environment ?? Platform.environment;
    final roots = <String>[];
    void addRoot(String? value) {
      if (value == null || value.trim().isEmpty) return;
      final normalized = p.normalize(p.absolute(value.trim()));
      if (!roots.contains(normalized)) roots.add(normalized);
    }

    addRoot(explicitDirectory);
    final current = p.normalize(p.absolute((workingDirectory ?? Directory.current.path).trim()));
    addRoot(current);
    addRoot(p.dirname(current));
    addRoot(env['MEDIALOG_HOME']);
    addRoot(p.dirname(Platform.resolvedExecutable));

    final initialRoots = List<String>.of(roots);
    for (final root in initialRoots) {
      var parent = p.dirname(root);
      for (var depth = 0; depth < 5 && parent != root; depth++) {
        addRoot(parent);
        final next = p.dirname(parent);
        if (next == parent) break;
        parent = next;
      }
    }

    String? installDir;
    for (final root in roots) {
      if (await File(p.join(root, 'AUTOMEDI.VER')).exists()) {
        installDir = root;
        break;
      }
    }
    if (installDir == null) {
      throw const MedialogConfigurationException(
        'AUTOMEDI.VER was not found. Start the generator with the application '
        'directory as its working directory or set MEDIALOG_HOME.',
      );
    }

    final ver = await _readIni(p.join(installDir, 'AUTOMEDI.VER'));
    String? dbIniPath;
    if (explicitDbAccessFile?.trim().isNotEmpty == true &&
        await File(explicitDbAccessFile!.trim()).exists()) {
      dbIniPath = p.normalize(p.absolute(explicitDbAccessFile.trim()));
    }
    for (final root in roots) {
      if (dbIniPath != null) break;
      final candidate = p.join(root, 'dbaccess.ini');
      if (await File(candidate).exists()) {
        dbIniPath = candidate;
        break;
      }
    }
    if (dbIniPath == null) {
      throw const MedialogConfigurationException(
        'dbaccess.ini was not found in the installation directory or its parent folders.',
      );
    }
    final dbIni = await _readIni(dbIniPath);
    final verKernel = ver['dbkernel'] ?? const <String, String>{};
    final dbKernel = dbIni['dbkernel'] ?? const <String, String>{};

    String first(Map<String, String> values, List<String> keys) {
      for (final key in keys) {
        final value = values[key.toLowerCase()]?.trim();
        if (value != null && value.isNotEmpty) return value;
      }
      return '';
    }

    final server = first(verKernel, ['ServerName']).isNotEmpty
        ? first(verKernel, ['ServerName'])
        : first(dbKernel, ['SERVER NAME', 'ServerName']);
    final database = first(verKernel, ['DatabaseName']).isNotEmpty
        ? first(verKernel, ['DatabaseName'])
        : first(dbKernel, ['DATABASE NAME', 'DatabaseName']);
    final user = first(dbKernel, ['LOGIN', 'USER NAME', 'UserName']).isNotEmpty
        ? first(dbKernel, ['LOGIN', 'USER NAME', 'UserName'])
        : first(verKernel, ['LOGIN', 'USER NAME', 'UserName']);
    final password = first(dbKernel, ['PASSWORD']).isNotEmpty
        ? first(dbKernel, ['PASSWORD'])
        : first(verKernel, ['PASSWORD']);
    final integratedValue = first(
      dbKernel,
      ['Integrated Security', 'Trusted_Connection'],
    ).isNotEmpty
        ? first(dbKernel, ['Integrated Security', 'Trusted_Connection'])
        : first(verKernel, ['Integrated Security', 'Trusted_Connection']);
    final integrated = integratedValue.toLowerCase();
    final integratedSecurity = integrated == 'true' ||
        integrated == 'yes' ||
        integrated == 'sspi' ||
        integrated == '1';
    if (server.isEmpty || database.isEmpty) {
      throw const MedialogConfigurationException(
        'SQL Server or database name is missing in AUTOMEDI.VER/dbaccess.ini.',
      );
    }
    if (!integratedSecurity && (user.isEmpty || password.isEmpty)) {
      throw const MedialogConfigurationException(
        'SQL login credentials are missing in dbaccess.ini. '
        'No fallback credentials will be guessed.',
      );
    }

    final richValue = first(verKernel, ['UseRichLetters']).isNotEmpty
        ? first(verKernel, ['UseRichLetters'])
        : first(dbKernel, ['UseRichLetters']);
    final useRichLetters = richValue.isEmpty
        ? null
        : const {'1': true, 'true': true, 'yes': true, '0': false,
                'false': false, 'no': false}[richValue.toLowerCase()];

    return MedialogInstallConfig(
      installDirectory: installDir,
      dbAccessFile: dbIniPath,
      server: server,
      database: database,
      user: user,
      password: password,
      integratedSecurity: integratedSecurity,
      useRichLetters: useRichLetters,
    );
  }

  @override
  String toString() =>
      'MedialogInstallConfig(server: $server, database: $database, '
      'integratedSecurity: $integratedSecurity)';
}

class MedialogConfigurationException implements Exception {
  const MedialogConfigurationException(this.message);
  final String message;

  @override
  String toString() => message;
}

Future<Map<String, Map<String, String>>> _readIni(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw MedialogConfigurationException('Configuration file not found: $path');
  }
  final bytes = await file.readAsBytes();
  String source;
  try {
    source = utf8.decode(bytes);
  } on FormatException {
    source = latin1.decode(bytes);
  }
  source = source.replaceFirst('\uFEFF', '');
  final result = <String, Map<String, String>>{};
  var section = '';
  for (final rawLine in source.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1).trim().toLowerCase();
      result.putIfAbsent(section, () => <String, String>{});
      continue;
    }
    final separator = line.indexOf('=');
    if (separator <= 0 || section.isEmpty) continue;
    final key = line.substring(0, separator).trim().toLowerCase();
    var value = line.substring(separator + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
         (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    result.putIfAbsent(section, () => <String, String>{})[key] = value;
  }
  return result;
}
