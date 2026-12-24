import 'dart:convert';
import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/tdb_request.dart';
import 'package:test/test.dart';

void main() {
  test('maps a complete REQ fixture into typed query sections', () {
    final encoded = File('test/fixtures/sample-request.req.base64')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s'), '');
    final request = const TDbRequestReader().read(
      base64.decode(encoded),
      sourceName: 'sample-request.req',
    );

    expect(request.className, 'TDBRequest');
    expect(request.componentName, 'Request');
    expect(request.select, hasLength(8));
    expect(request.from, hasLength(3));
    expect(request.where, hasLength(2));
    expect(request.compiled, false);
    expect(request.autoJoin, true);
    expect(request.select.first['Origin'], 'FM_ORG');
    expect(request.select.first['Alias'], 'FM_ORG_ID');
  });

  test('maps an R1 resource as a TDBRequest component', () {
    final encoded = File('test/fixtures/sample-resource.r1.base64')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s'), '');
    final request = const TDbRequestReader().read(
      base64.decode(encoded),
      sourceName: 'sample-resource.r1',
    );

    expect(request.className, 'TDBRequest');
    expect(request.componentName, isEmpty);
    expect(request.select, hasLength(1));
    expect(request.select.single['Title'], 'Адрес');
  });
}
