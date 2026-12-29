import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'medialog_install_config.dart';
import 'sql_server_bridge.dart';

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

    final preferences = await SharedPreferences.getInstance();
    final decoded = await const SqlServerBridge().loadTemplate(
      server: config.server,
      database: config.database,
      integratedSecurity: config.integratedSecurity,
      user: config.user,
      password: config.password,
      templateId: templateId,
      encrypt: preferences.getBool('db_encrypt') ?? false,
      trustServerCertificate: preferences.getBool('db_trust_server_certificate') ?? true,
      useManagedNetworkingOnWindows:
          preferences.getBool('db_allow_legacy_tls_login') ?? false,
    );
    final row = (decoded['template'] as Map).cast<String, dynamic>();
    final disk = (decoded['disk'] as Map?)?.cast<String, dynamic>();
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

    // Medialog stores the BaseFiles root in virtual-disk paths as the
    // symbolic token [basepath]. It must be expanded before path joining and
    // existence checks; otherwise the token is treated as a literal directory.
    final diskPathRaw = disk?['PHYSICAL_PATH']?.toString();
    final diskPath = diskPathRaw == null || diskPathRaw.trim().isEmpty
        ? null
        : _expandBasePathToken(diskPathRaw, config.baseFilesDirectory!);
    final resolvedFileName =
        _expandBasePathToken(fileName, config.baseFilesDirectory!);
    final virtualDiskId = _asInt(row['VIRTUAL_DISKS_ID']);
    if (!p.isAbsolute(resolvedFileName) &&
        virtualDiskId != null &&
        (diskPath == null || diskPath.isEmpty)) {
      throw TemplateLoadException(
        'Virtual disk $virtualDiskId referenced by TEMPLATE_ID=$templateId '
        'could not be resolved.',
      );
    }
    final basePath = p.isAbsolute(resolvedFileName)
        ? resolvedFileName
        : diskPath == null || diskPath.isEmpty
            ? p.join(config.baseFilesDirectory!, resolvedFileName)
            : p.join(diskPath, resolvedFileName);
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

String _expandBasePathToken(String value, String baseFilesDirectory) {
  return value.replaceAll(
    RegExp(r'\[basepath\]', caseSensitive: false),
    baseFilesDirectory,
  );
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

