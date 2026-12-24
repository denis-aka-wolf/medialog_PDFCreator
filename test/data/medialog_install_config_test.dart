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


    test('loads server and database without dbaccess.ini', () async {
      final install = await Directory.systemTemp.createTemp('medialog-install-');
      addTearDown(() => install.delete(recursive: true));
      await File('${install.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=SQLHOST
DatabaseName=CLINIC
''');
      final config = await MedialogInstallConfig.discover(
        explicitDirectory: install.path,
        environment: const {},
        workingDirectory: install.path,
      );
      expect(config.installDirectory, install.path);
      expect(config.server, 'SQLHOST');
      expect(config.database, 'CLINIC');
      expect(config.user, 'sa');
      expect(config.password, 'system');
    });


    test('resolves Medialog AUTOMEDI.INI to a sibling BaseFiles directory', () async {
      final root = await Directory.systemTemp.createTemp('medialog-layout-');
      addTearDown(() => root.delete(recursive: true));
      final medialog = Directory('${root.path}/Medialog');
      final baseFiles = Directory('${root.path}/BaseFiles');
      await medialog.create();
      await baseFiles.create();
      await File('${medialog.path}/AUTOMEDI.INI').writeAsString('''
[Database]
Working=${baseFiles.path}
''');
      await File('${baseFiles.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=SQLHOST
DatabaseName=CLINIC
''');
      final appDir = Directory('${medialog.path}/modules/medialog_PDFCreator');
      await appDir.create(recursive: true);
      final config = await MedialogInstallConfig.discover(
        workingDirectory: appDir.path,
        executableDirectory: appDir.path,
        environment: const {},
      );
      expect(config.medialogDirectory, medialog.path);
      expect(config.baseFilesDirectory, baseFiles.path);
      expect(config.installDirectory, baseFiles.path);
    });

    test('rejects missing server and database settings', () async {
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
