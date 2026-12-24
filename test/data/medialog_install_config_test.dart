import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  group('MedialogInstallConfig', () {
    test('reads server, database and SQL credentials from installation INI', () async {
      final directory = await Directory.systemTemp.createTemp('medialog-config-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=SQLHOST\\MED
DatabaseName=CLINIC
''');
      await File('${directory.path}/dbaccess.ini').writeAsString('''
[DBKERNEL]
LOGIN=report_user
PASSWORD=not-a-real-password
UseRichLetters=1
''');

      final config = await MedialogInstallConfig.discover(
        explicitDirectory: directory.path,
        environment: const {},
        workingDirectory: directory.path,
      );

      expect(config.server, r'SQLHOST\MED');
      expect(config.database, 'CLINIC');
      expect(config.user, 'report_user');
      expect(config.password, 'not-a-real-password');
      expect(config.integratedSecurity, isFalse);
      expect(config.useRichLetters, isTrue);
      expect(config.toString(), isNot(contains('not-a-real-password')));
    });

    test('does not guess credentials when the configuration is incomplete', () async {
      final directory = await Directory.systemTemp.createTemp('medialog-config-empty-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=SQLHOST
DatabaseName=CLINIC
''');
      await File('${directory.path}/dbaccess.ini').writeAsString('[DBKERNEL]\n');

      await expectLater(
        MedialogInstallConfig.discover(
          explicitDirectory: directory.path,
          environment: const {},
          workingDirectory: directory.path,
        ),
        throwsA(isA<MedialogConfigurationException>()),
      );
    });
  });
}
