import 'dart:convert';
import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/tpf0_reader.dart';
import 'package:test/test.dart';

void main() {
  test('decodes the authentic sample-request.req Delphi stream', () {
    final encoded = File('test/fixtures/sample-request.req.base64')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s'), '');
    final bytes = base64.decode(encoded);
    final root = Tpf0Reader(
      bytes.sublist(20),
      sourceName: 'sample-request.req#TPF0',
    ).readObject();

    expect(root.className, 'TDBRequest');
    expect(root.componentName, 'Request');

    final select = root.properties['Select'] as Tpf0Collection;
    final from = root.properties['From'] as Tpf0Collection;
    final where = root.properties['Where'] as Tpf0Collection;
    expect(select.items, hasLength(8));
    expect(from.items, hasLength(3));
    expect(where.items, hasLength(2));
    expect(root.properties['Compiled'], false);
    expect(root.properties['AutoJoin'], true);

    expect(select.items.first['Origin'], 'FM_ORG');
    expect(select.items.first['Alias'], 'FM_ORG_ID');
    expect(select.items.first['DataType'], 'dtAutoinc');
    expect(select.items.first['Enabled'], true);
    expect(where.items.first['Group'], 0);
    expect(where.items.first['IsHaving'], false);
  });

  test('decodes the authentic sample-resource.r1 resource stream', () {
    final encoded = File('test/fixtures/sample-resource.r1.base64')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s'), '');
    final bytes = base64.decode(encoded);
    final root = Tpf0Reader(
      bytes.sublist(20),
      sourceName: 'sample-resource.r1#TPF0',
    ).readObject();

    expect(root.className, 'TDBRequest');
    expect(root.componentName, isEmpty);
    final select = root.properties['Select'] as Tpf0Collection;
    expect(select.items, hasLength(1));
    expect(select.items.single['Title'], 'Адрес');
    expect(root.properties['Compiled'], false);
  });
}
