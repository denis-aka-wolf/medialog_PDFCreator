import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'medialog_install_config.dart';

class TemplateSourceRecord {
  const TemplateSourceRecord({
    required this.id,
    required this.fileName,
    required this.descriptor,
    required this.isGroup,
    required this.tableName,
    required this.localRequestId,
    required this.folderTypeId,
    required this.headFootId,
    required this.printMode,
    required this.pageParameters,
    required this.virtualDiskId,
    required this.virtualDiskPath,
    required this.filePath,
  });

  final int id;
  final String fileName;
  final String descriptor;
  final bool isGroup;
  final String tableName;
  final int? localRequestId;
  final int? folderTypeId;
  final int? headFootId;
  final int? printMode;
  final String? pageParameters;
  final int? virtualDiskId;
  final String? virtualDiskPath;
  final String filePath;
}

class TemplateSourceLoader {
  const TemplateSourceLoader();

  Future<TemplateSourceRecord> load({
    required int templateId,
    required MedialogInstallConfig config,
  }) async {
    if (templateId <= 0) {
      throw ArgumentError.value(templateId, 'templateId', 'Must be positive.');
    }

    if (!config.integratedSecurity &&
        (config.user.trim().isEmpty || config.password.isEmpty)) {
      throw const TemplateLoadException(
        'SQL login is not configured. Open Database connection settings, enter the SQL Server login and password, and save the settings.',
      );
    }

    final payload = <String, Object?>{
      'server': config.server,
      'database': config.database,
      'user': config.user,
      'password': config.password,
      'integratedSecurity': config.integratedSecurity,
      'templateId': templateId,
    };
    final process = await Process.start(
      'powershell.exe',
      const [
        '-NoLogo',
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        _queryScript,
      ],
      runInShell: false,
    );
    final stdoutFuture = process.stdout.transform(utf8.decoder).join();
    final stderrFuture = process.stderr.transform(utf8.decoder).join();
    process.stdin.write(jsonEncode(payload));
    await process.stdin.close();

    final exit = await process.exitCode.timeout(
      const Duration(seconds: 45),
      onTimeout: () {
        process.kill();
        throw const TemplateLoadException('SQL Server request timed out.');
      },
    );
    final stdout = await stdoutFuture;
    final stderr = await stderrFuture;
    if (exit != 0) {
      throw TemplateLoadException(
        'Could not load TEMPLATE_ID=$templateId from SQL Server. '
        '${_safePowerShellError(stderr)}',
      );
    }

    final decoded = jsonDecode(stdout);
    if (decoded is! Map<String, dynamic> ||
        decoded['template'] is! Map<String, dynamic>) {
      throw const TemplateLoadException(
        'SQL Server returned an invalid template record.',
      );
    }
    final row = decoded['template'] as Map<String, dynamic>;
    final disk = decoded['disk'] as Map<String, dynamic>?;
    final isGroup = row['IS_GROUP'] == true ||
        row['IS_GROUP']?.toString() == '1';
    if (isGroup) {
      throw TemplateLoadException(
        'TEMPLATE_ID=$templateId is a group template. Group expansion is not implemented.',
      );
    }
    final fileName = (row['FileName'] ?? '').toString().trim();
    if (fileName.isEmpty) {
      throw TemplateLoadException(
        'TEMPLATE_ID=$templateId has an empty FileName.',
      );
    }

    final diskPath = disk?['PHYSICAL_PATH']?.toString();
    final virtualDiskId = _asInt(row['VIRTUAL_DISKS_ID']);
    if (!p.isAbsolute(fileName) &&
        virtualDiskId != null &&
        (diskPath == null || diskPath.isEmpty)) {
      throw TemplateLoadException(
        'Virtual disk $virtualDiskId referenced by TEMPLATE_ID=$templateId '
        'could not be resolved.',
      );
    }
    final basePath = p.isAbsolute(fileName)
        ? fileName
        : diskPath == null || diskPath.isEmpty
            ? p.join(config.installDirectory, fileName)
            : p.join(diskPath, fileName);
    final resolved = await _resolveTemplateFile(
      basePath,
      useRichLetters: config.useRichLetters,
    );

    return TemplateSourceRecord(
      id: templateId,
      fileName: fileName,
      descriptor: (row['Descriptor'] ?? '').toString(),
      isGroup: isGroup,
      tableName: (row['TABLENAME'] ?? '').toString(),
      localRequestId: _asInt(row['LOC_REQ_ID']),
      folderTypeId: _asInt(row['MOTCONSU_FLDR_TYPES_ID']),
      headFootId: _asInt(row['HeadFoot_ID']),
      printMode: _asInt(row['PRT_MODE']),
      pageParameters: row['PAGEPRM']?.toString(),
      virtualDiskId: virtualDiskId,
      virtualDiskPath: diskPath,
      filePath: resolved,
    );
  }
}

class TemplateLoadException implements Exception {
  const TemplateLoadException(this.message);
  final String message;

  @override
  String toString() => message;
}

int? _asInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  return int.tryParse(value.toString());
}

Future<String> _resolveTemplateFile(
  String basePath, {
  required bool? useRichLetters,
}) async {
  final exact = File(basePath);
  if (await exact.exists()) return exact.absolute.path;

  final extension = p.extension(basePath).toLowerCase();
  if (extension.isNotEmpty) {
    throw TemplateLoadException('Template file does not exist: $basePath');
  }

  final rtf = File('$basePath.RTF');
  final hed = File('$basePath.HED');
  final hasRtf = await rtf.exists();
  final hasHed = await hed.exists();
  if (hasRtf && hasHed) {
    if (useRichLetters == true) return rtf.absolute.path;
    if (useRichLetters == false) return hed.absolute.path;
    throw TemplateLoadException(
      'Both RTF and HED files exist for "$basePath", but UseRichLetters '
      'was not found in configuration.',
    );
  }
  if (hasRtf) return rtf.absolute.path;
  if (hasHed) return hed.absolute.path;
  throw TemplateLoadException(
    'Template file was not found. Checked "$basePath", "$basePath.RTF" '
    'and "$basePath.HED".',
  );
}

String _safePowerShellError(String stderr) {
  final text = stderr.trim();
  if (text.isEmpty) return 'PowerShell returned a non-zero exit code.';
  return text.replaceAll(RegExp(r'(password\s*=\s*)[^;\s]+', caseSensitive: false), r'$1[redacted]');
}

const String _queryScript = r'''
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
$payloadText = [Console]::In.ReadToEnd()
$payload = ConvertFrom-Json -InputObject $payloadText
$builder = New-Object -TypeName System.Data.SqlClient.SqlConnectionStringBuilder
$builder.DataSource = [string]$payload.server
$builder.InitialCatalog = [string]$payload.database
$builder.ApplicationName = 'PDF document renderer'
$builder.ConnectTimeout = 15
if ([bool]$payload.integratedSecurity) {
  $builder.IntegratedSecurity = $true
} else {
  $builder.UserID = [string]$payload.user
  $builder.Password = [string]$payload.password
}
$connection = New-Object -TypeName System.Data.SqlClient.SqlConnection -ArgumentList $builder.ConnectionString
try {
  $connection.Open()
  $command = $connection.CreateCommand()
  $command.CommandTimeout = 30
  $command.CommandText = @'
SELECT [TEMPLATE_ID], [Type], [FileName], [Descriptor], [Form], [IS_GROUP],
       [TABLENAME], [LOC_REQ_ID], [PAGEPRM], [VIRTUAL_DISKS_ID],
       [MOTCONSU_FLDR_TYPES_ID], [HeadFoot_ID], [PRT_MODE]
FROM [TEMPLATE]
WHERE [TEMPLATE_ID] = @templateId;
'@
  [void]$command.Parameters.Add('@templateId', [System.Data.SqlDbType]::Int)
  $command.Parameters['@templateId'].Value = [int]$payload.templateId
  $reader = $command.ExecuteReader()
  if (-not $reader.Read()) {
    throw "TEMPLATE_ID=$($payload.templateId) was not found."
  }
  $template = @{}
  for ($i = 0; $i -lt $reader.FieldCount; $i++) {
    $value = $reader.GetValue($i)
    if ($value -is [System.DBNull]) { $value = $null }
    $template[$reader.GetName($i)] = $value
  }
  $reader.Close()

  $disk = $null
  if ($null -ne $template['VIRTUAL_DISKS_ID']) {
    $diskCommand = $connection.CreateCommand()
    $diskCommand.CommandTimeout = 30
    $diskCommand.CommandText = @'
SELECT [VIRTUAL_DISKS_ID], [PHYSICAL_PATH]
FROM [VIRTUAL_DISKS]
WHERE [VIRTUAL_DISKS_ID] = @diskId;
'@
    [void]$diskCommand.Parameters.Add('@diskId', [System.Data.SqlDbType]::Int)
    $diskCommand.Parameters['@diskId'].Value = [int]$template['VIRTUAL_DISKS_ID']
    $diskReader = $diskCommand.ExecuteReader()
    if ($diskReader.Read()) {
      $physicalPath = $diskReader.GetValue(1)
      if ($physicalPath -is [System.DBNull]) { $physicalPath = $null }
      $disk = @{
        VIRTUAL_DISKS_ID = $diskReader.GetValue(0)
        PHYSICAL_PATH = $physicalPath
      }
    }
    $diskReader.Close()
  }

  @{ template = $template; disk = $disk } |
    ConvertTo-Json -Depth 8 -Compress
} finally {
  $connection.Dispose()
}
''';
