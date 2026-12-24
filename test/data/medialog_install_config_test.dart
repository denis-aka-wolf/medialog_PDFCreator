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


    test('uses dbaccess.ini from a separately selected directory', () async {
      final install = await Directory.systemTemp.createTemp('medialog-install-');
      final databaseConfig = await Directory.systemTemp.createTemp('medialog-dbaccess-');
      addTearDown(() => install.delete(recursive: true));
      addTearDown(() => databaseConfig.delete(recursive: true));
      await File('${install.path}/AUTOMEDI.VER').writeAsString('[DBKERNEL]\\nServerName=SQLHOST\\nDatabaseName=CLINIC\\n');
      final dbFile = File('${databaseConfig.path}/dbaccess.ini');
      await dbFile.writeAsString('[DBKERNEL]\\nLOGIN=report_user\\nPASSWORD=not-a-real-password\\n');
      final config = await MedialogInstallConfig.discover(
        explicitDirectory: install.path,
        explicitDbAccessFile: dbFile.path,
        environment: const {},
        workingDirectory: install.path,
      );
      expect(config.installDirectory, install.path);
      expect(config.dbAccessFile, dbFile.path);
      expect(config.server, 'SQLHOST');
      expect(config.database, 'CLINIC');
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
