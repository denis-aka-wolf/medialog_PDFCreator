import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  group('TemplateCatalogItem', () {
    test('reads a group row from TEMPLATE', () {
      final item = TemplateCatalogItem.fromRow({
        'TEMPLATE_ID': 12,
        'Descriptor': 'Группа документов',
        'FileName': '',
        'Type': 3,
        'N_ORDER': 4,
        'IS_GROUP': true,
        'TEMPLATE_PARENT_ID': 0,
        'VIRTUAL_DISKS_ID': null,
      });

      expect(item.id, 12);
      expect(item.descriptor, 'Группа документов');
      expect(item.isGroup, isTrue);
      expect(item.parentId, 0);
      expect(item.order, 4);
      expect(item.virtualDiskId, isNull);
    });

    test('reads a leaf template row and optional context fields', () {
      final item = TemplateCatalogItem.fromRow({
        'TEMPLATE_ID': '7593',
        'Descriptor': 'Приём врача',
        'FileName': 'TEM7593',
        'Type': '1',
        'N_ORDER': '7',
        'IS_GROUP': 0,
        'TEMPLATE_PARENT_ID': 12,
        'PRT_MODE': 1,
        'TABLENAME': 'PATIENTS',
        'LOC_REQ_ID': 0,
        'MOTCONSU_FLDR_TYPES_ID': 0,
        'VIRTUAL_DISKS_ID': 5,
      });

      expect(item.id, 7593);
      expect(item.descriptor, 'Приём врача');
      expect(item.fileName, 'TEM7593');
      expect(item.isGroup, isFalse);
      expect(item.parentId, 12);
      expect(item.printMode, 1);
      expect(item.tableName, 'PATIENTS');
      expect(item.localRequestId, 0);
      expect(item.folderTypeId, 0);
      expect(item.virtualDiskId, 5);
    });
  });
}
