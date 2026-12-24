import 'dart:convert';
import 'dart:io';

import 'package:medialog_pdf_creator/src/formats/tpf0_reader.dart';
import 'package:test/test.dart';

void main() {
  test('decodes the sample request stream', () {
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

  test('decodes the sample resource stream and UTF-16 title', () {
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

  test('preserves long ANSI strings as raw bytes', () {
    final stream = <int>[
      ...ascii.encode('TPF0'),
      1, 0x41, // class A
      0, // empty component name
      1, 0x58, // property X
      12, 2, 0, 0, 0, 0x80, 0xff, // vaLString
      0, 0, // property terminator and observed root trailer
    ];
    final root = Tpf0Reader(stream).readObject();
    final value = root.properties['X'] as Tpf0AnsiString;
    expect(value.bytes, [0x80, 0xff]);
  });

  test('preserves non-ASCII short-string bytes without guessing a code page', () {
    final stream = <int>[
      ...ascii.encode('TPF0'),
      1, 0x41,
      0,
      1, 0x58,
      6, 2, 0, 0xff,
      0, 0,
    ];
    final root = Tpf0Reader(stream).readObject();
    final value = root.properties['X'] as Tpf0AnsiString;
    expect(value.bytes, [0, 0xff]);
  });

  test('exposes Delphi nil as a public typed value', () {
    final stream = <int>[
      ...ascii.encode('TPF0'),
      1, 0x41,
      0,
      1, 0x58,
      13,
      0, 0,
    ];
    final root = Tpf0Reader(stream).readObject();
    expect(root.properties['X'], isA<Tpf0NilValue>());
  });
  test('rejects unknown value tags with an offset-aware exception', () {
    final stream = <int>[
      ...ascii.encode('TPF0'),
      1, 0x41,
      0,
      1, 0x58,
      0xff,
      0, 0,
    ];
    expect(
      () => Tpf0Reader(stream, sourceName: 'unknown-tag.req').readObject(),
      throwsA(isA<Exception>()),
    );
  });

  test('rejects truncated length-prefixed values', () {
    final stream = <int>[
      ...ascii.encode('TPF0'),
      1, 0x41,
      0,
      1, 0x58,
      12, 4, 0, 0, 0, 0x41,
      0, 0,
    ];
    expect(
      () => Tpf0Reader(stream, sourceName: 'truncated.req').readObject(),
      throwsA(isA<Exception>()),
    );
  });

}
