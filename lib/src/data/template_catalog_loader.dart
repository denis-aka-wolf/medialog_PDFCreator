import 'package:shared_preferences/shared_preferences.dart';

import 'medialog_install_config.dart';
import 'sql_server_bridge.dart';

/// Строка каталога TEMPLATE. Содержит только поля, которые используются
/// для навигации и выбора макета; физический файл загружается отдельно.
class TemplateCatalogItem {
  const TemplateCatalogItem({
    required this.id,
    required this.descriptor,
    required this.fileName,
    required this.type,
    required this.order,
    required this.isGroup,
    required this.parentId,
    this.printMode,
    this.tableName,
    this.localRequestId,
    this.folderTypeId,
    this.virtualDiskId,
  });

  final int id;
  final String descriptor;
  final String fileName;
  final String type;
  final int order;
  final bool isGroup;
  final int parentId;
  final int? printMode;
  final String? tableName;
  final int? localRequestId;
  final int? folderTypeId;
  final int? virtualDiskId;

  factory TemplateCatalogItem.fromRow(Map<String, dynamic> row) {
    int number(Object? value, [int fallback = 0]) {
      if (value is int) return value;
      return int.tryParse(value?.toString() ?? '') ?? fallback;
    }

    final groupValue = row['IS_GROUP'];
    return TemplateCatalogItem(
      id: number(row['TEMPLATE_ID']),
      descriptor: (row['Descriptor'] ?? '').toString().trim(),
      fileName: (row['FileName'] ?? '').toString().trim(),
      type: (row['Type'] ?? '').toString().trim(),
      order: number(row['N_ORDER']),
      isGroup: groupValue == true || groupValue?.toString() == '1',
      parentId: number(row['TEMPLATE_PARENT_ID']),
      printMode: row['PRT_MODE'] == null ? null : number(row['PRT_MODE']),
      tableName: row['TABLENAME']?.toString(),
      localRequestId: row['LOC_REQ_ID'] == null ? null : number(row['LOC_REQ_ID']),
      folderTypeId: row['MOTCONSU_FLDR_TYPES_ID'] == null
          ? null
          : number(row['MOTCONSU_FLDR_TYPES_ID']),
      virtualDiskId: row['VIRTUAL_DISKS_ID'] == null
          ? null
          : number(row['VIRTUAL_DISKS_ID']),
    );
  }
}

/// Загружает один уровень дерева макетов из TEMPLATE.
class TemplateCatalogLoader {
  const TemplateCatalogLoader({this.bridge = const SqlServerBridge()});

  final SqlServerBridge bridge;

  Future<List<TemplateCatalogItem>> load({
    required MedialogInstallConfig config,
    required int parentId,
  }) async {
    if (!config.integratedSecurity &&
        (config.user.trim().isEmpty || config.password.isEmpty)) {
      throw StateError(
        'Не настроена SQL-аутентификация. Сохрани логин и пароль '
        'в разделе подключения к базе данных.',
      );
    }
    final preferences = await SharedPreferences.getInstance();
    final rows = await bridge.listTemplates(
      server: config.server,
      database: config.database,
      integratedSecurity: config.integratedSecurity,
      user: config.user,
      password: config.password,
      parentId: parentId,
      encrypt: preferences.getBool('db_encrypt') ?? false,
      trustServerCertificate:
          preferences.getBool('db_trust_server_certificate') ?? true,
      useManagedNetworkingOnWindows:
          preferences.getBool('db_allow_legacy_tls_login') ?? false,
    );
    return rows
        .map(TemplateCatalogItem.fromRow)
        .where((item) => item.id > 0)
        .toList(growable: false);
  }
}
