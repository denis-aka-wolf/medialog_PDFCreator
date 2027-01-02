import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Starts the isolated 32-bit process that hosts the Medialog HighEdit ActiveX.
class HighEditActiveXBridge {
  const HighEditActiveXBridge();

  Future<Map<String, dynamic>> render({
    required String sourcePath,
    required String outputPath,
    String? medialogDirectory,
    String? baseFilesDirectory,
    int printMode = 0,
    String printerName = 'Microsoft Print to PDF',
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('HighEdit ActiveX доступен только в Windows.');
    }
    final executable = await _findExecutable();
    if (executable == null) {
      throw StateError(
        'HighEdit ActiveX Bridge не найден. Соберите '
        'tools/high_edit_activex_bridge/HighEdit.ActiveXBridge.csproj.',
      );
    }

    final process = await Process.start(
      executable.path,
      const [],
      workingDirectory: _existingDirectory(medialogDirectory) ??
          _existingDirectory(baseFilesDirectory) ?? executable.parent.path,
      runInShell: false,
    );
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode({
      'sourcePath': sourcePath,
      'outputPath': outputPath,
      'medialogDirectory': medialogDirectory,
      'baseFilesDirectory': baseFilesDirectory,
      'printMode': printMode,
      'printerName': printerName,
    }));
    await process.stdin.close();

    final exitCode = await process.exitCode.timeout(
      const Duration(minutes: 4),
      onTimeout: () {
        process.kill();
        throw TimeoutException('HighEdit ActiveX Bridge не ответил за 4 минуты.');
      },
    );
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    Map<String, dynamic> response;
    try {
      final decoded = jsonDecode(stdout);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Ответ не является JSON-объектом.');
      }
      response = decoded;
    } catch (error) {
      throw StateError(
        'HighEdit Bridge завершился с кодом $exitCode. '
        'Ответ: $stdout. Диагностика: $stderr. Ошибка протокола: $error',
      );
    }
    if (exitCode != 0 || response['ok'] != true) {
      final message = response['error']?.toString();
      throw StateError(
        message == null || message.isEmpty
            ? 'HighEdit Bridge завершился с кодом $exitCode. $stderr'
            : message,
      );
    }
    return Map<String, dynamic>.from(response['render'] as Map);
  }

  String? _existingDirectory(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final directory = Directory(value.trim());
    return directory.existsSync() ? directory.absolute.path : null;
  }

  Future<File?> _findExecutable() async {
    final override = Platform.environment['PDF_CREATOR_HIGH_EDIT_BRIDGE'];
    if (override != null && override.trim().isNotEmpty) {
      final file = File(override.trim());
      if (await file.exists()) return file;
    }

    final appDirectory = File(Platform.resolvedExecutable).parent;
    final bundled = File(p.join(appDirectory.path, 'HighEdit.ActiveXBridge.exe'));
    if (await bundled.exists()) return bundled;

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
        'high_edit_activex_bridge',
        'bin',
        'Release',
        'net10.0-windows',
        'win-x86',
        'publish',
        'HighEdit.ActiveXBridge.exe',
      ));
      if (await candidate.exists()) return candidate;
    }
    return null;
  }
}
