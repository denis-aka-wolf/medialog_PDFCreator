import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// SQL connection settings resolved from AUTOMEDI.VER and its installation.
class MedialogInstallConfig {
  const MedialogInstallConfig({
    required this.installDirectory,
    required this.server,
    required this.database,
    required this.user,
    required this.password,
    required this.integratedSecurity,
    required this.useRichLetters,
    this.medialogDirectory,
    this.baseFilesDirectory,
    this.dbAccessFile,
  });

  /// Kept for compatibility: this is the BaseFiles directory.
  final String installDirectory;
  final String? medialogDirectory;
  final String? baseFilesDirectory;
  final String? dbAccessFile;
  final String server;
  final String database;
  final String user;
  final String password;
  final bool integratedSecurity;
  final bool? useRichLetters;

  static Future<MedialogInstallConfig> discover({
    String? explicitDirectory,
    String? explicitMedialogDirectory,
    String? explicitBaseFilesDirectory,
    String? explicitDbAccessFile,
    Map<String, String>? environment,
    String? workingDirectory,
    String? executableDirectory,
    String? overrideServer,
    String? overrideDatabase,
    String? overrideUser,
    String? overridePassword,
    bool? overrideIntegratedSecurity,
  }) async {
    final env = environment ?? Platform.environment;
    String norm(String value) => p.normalize(p.absolute(value.trim()));
    final medialogCandidates = <String>[];
    final baseCandidates = <String>[];

    void add(List<String> list, String? value) {
      if (value == null || value.trim().isEmpty) return;
      final path = norm(value);
      if (!list.contains(path)) list.add(path);
    }

    add(medialogCandidates, explicitMedialogDirectory);
    add(baseCandidates, explicitBaseFilesDirectory);
    // Legacy --config-dir / explicitDirectory means the directory containing VER.
    add(baseCandidates, explicitDirectory);
    add(medialogCandidates, env['MEDIALOG_HOME']);
    add(baseCandidates, env['BASEFILES_HOME']);

    final current = norm(workingDirectory ?? Directory.current.path);
    final executable = norm(executableDirectory ?? p.dirname(Platform.resolvedExecutable));
    for (final root in [current, executable]) {
      add(medialogCandidates, root);
      add(baseCandidates, root);
      // Supported deployment layouts:
      // <Medialog|BaseFiles>\\modules\\medialog_PDFCreator
      if (p.basename(root).toLowerCase() == 'medialog_pdfcreator' &&
          p.basename(p.dirname(root)).toLowerCase() == 'modules') {
        final installRoot = p.dirname(p.dirname(root));
        if (await File(p.join(installRoot, 'AUTOMEDI.INI')).exists()) {
          add(medialogCandidates, installRoot);
        }
        if (await File(p.join(installRoot, 'AUTOMEDI.VER')).exists()) {
          add(baseCandidates, installRoot);
        }
      }
      add(medialogCandidates, p.dirname(root));
      add(baseCandidates, p.dirname(root));
      add(medialogCandidates, p.dirname(p.dirname(root)));
      add(baseCandidates, p.dirname(p.dirname(root)));
    }

    String? medialogDir;
    for (final candidate in medialogCandidates) {
      if (await File(p.join(candidate, 'AUTOMEDI.INI')).exists()) {
        medialogDir = candidate;
        break;
      }
    }

    String? baseFilesDir;
    for (final candidate in baseCandidates) {
      if (await File(p.join(candidate, 'AUTOMEDI.VER')).exists()) {
        baseFilesDir = candidate;
        break;
      }
    }

    // AUTOMEDI.INI contains the BaseFiles location. The exact key varies by
    // installation, so inspect path-valued entries and accept only a value
    // that resolves to a directory containing AUTOMEDI.VER. Never interpret
    // Database/Working or Database/Server as SQL connection settings.
    if (baseFilesDir == null && medialogDir != null) {
      final ini = await _readIni(p.join(medialogDir, 'AUTOMEDI.INI'));
      for (final section in ini.values) {
        for (final rawValue in section.values) {
          final value = rawValue.trim().replaceAll('"', '');
          if (value.isEmpty) continue;
          final resolved = p.isAbsolute(value)
              ? norm(value)
              : norm(p.join(medialogDir, value));
          if (await File(p.join(resolved, 'AUTOMEDI.VER')).exists()) {
            baseFilesDir = resolved;
            break;
          }
        }
        if (baseFilesDir != null) break;
      }
    }

    // Also check the conventional sibling directory when the INI path is
    // absent or uses a representation not yet understood.
    if (baseFilesDir == null && medialogDir != null) {
      final sibling = p.join(p.dirname(medialogDir), 'BaseFiles');
      if (await File(p.join(sibling, 'AUTOMEDI.VER')).exists()) {
        baseFilesDir = sibling;
      }
    }

    if (baseFilesDir == null) {
      throw const MedialogConfigurationException(
        'AUTOMEDI.VER was not found. Select the BaseFiles directory with '
        '--basefiles-dir, or configure MEDIALOG_HOME and BASEFILES_HOME.',
      );
    }

    if (medialogDir == null) {
      final sibling = p.join(p.dirname(baseFilesDir), 'Medialog');
      if (await File(p.join(sibling, 'AUTOMEDI.INI')).exists()) {
        medialogDir = sibling;
      } else {
        for (final candidate in [p.dirname(baseFilesDir), current, executable]) {
          if (await File(p.join(candidate, 'AUTOMEDI.INI')).exists()) {
            medialogDir = candidate;
            break;
          }
        }
      }
    }

    final ver = await _readIni(p.join(baseFilesDir, 'AUTOMEDI.VER'));
    final verKernel = ver['dbkernel'] ?? const <String, String>{};

    String first(Map<String, String> values, List<String> keys) {
      for (final key in keys) {
        final value = values[key.toLowerCase()]?.trim();
        if (value != null && value.isNotEmpty) return value;
      }
      return '';
    }

    final server = (overrideServer?.trim().isNotEmpty == true)
        ? overrideServer!.trim() : first(verKernel, ['ServerName']);
    final database = (overrideDatabase?.trim().isNotEmpty == true)
        ? overrideDatabase!.trim() : first(verKernel, ['DatabaseName']);
    final user = '';
    final password = '';
    final integratedValue = first(
      verKernel,
      ['Integrated Security', 'Trusted_Connection'],
    ).toLowerCase();
    final integratedSecurity = overrideIntegratedSecurity ??
        (integratedValue == 'true' || integratedValue == 'yes' ||
            integratedValue == 'sspi' || integratedValue == '1');

    if (server.isEmpty || database.isEmpty) {
      throw const MedialogConfigurationException(
        'SQL Server or database name is missing in AUTOMEDI.VER [DBKERNEL].',
      );
    }

    final effectiveUser = overrideUser ?? user;
    final effectivePassword = overridePassword ?? password;
    if (!integratedSecurity && effectiveUser.trim().isEmpty) {
      // Credentials are supplied by the application's connection settings.
    }
    final richValue = first(verKernel, ['UseRichLetters']);
    final useRichLetters = richValue.isEmpty
        ? null
        : const {'1': true, 'true': true, 'yes': true, '0': false,
                'false': false, 'no': false}[richValue.toLowerCase()];

    return MedialogInstallConfig(
      installDirectory: baseFilesDir,
      medialogDirectory: medialogDir,
      baseFilesDirectory: baseFilesDir,
      server: server,
      database: database,
      user: effectiveUser,
      password: effectivePassword,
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
