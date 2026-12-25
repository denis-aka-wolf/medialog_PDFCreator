import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  group('MedialogInstallConfig', () {
    test('reads server and database from AUTOMEDI.VER without importing credentials', () async {
      final directory = await Directory.systemTemp.createTemp('medialog-config-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=SQLHOST\\MED
DatabaseName=CLINIC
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
      expect(config.user, isEmpty);
      expect(config.password, isEmpty);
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
      expect(config.user, isEmpty);
      expect(config.password, isEmpty);
    });


    test('can discover installation paths while server and database are entered in the app', () async {
      final directory = await Directory.systemTemp.createTemp('medialog-config-no-sql-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/AUTOMEDI.VER').writeAsString('[DBKERNEL]\\n');
      final config = await MedialogInstallConfig.discover(
        explicitDirectory: directory.path,
        environment: const {},
        workingDirectory: directory.path,
        allowMissingConnectionSettings: true,
      );
      expect(config.installDirectory, directory.path);
      expect(config.server, isEmpty);
      expect(config.database, isEmpty);
    });

    test('uses application-supplied SQL credentials without reading them from AUTOMEDI.VER', () async {
      final directory = await Directory.systemTemp.createTemp('medialog-config-override-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=FILESERVER
DatabaseName=FILEDB
LOGIN=ignored_user
PASSWORD=ignored_password
''');
      final config = await MedialogInstallConfig.discover(
        explicitDirectory: directory.path,
        environment: const {},
        workingDirectory: directory.path,
        overrideUser: 'app_user',
        overridePassword: 'app_password',
        overrideIntegratedSecurity: false,
      );
      expect(config.server, 'FILESERVER');
      expect(config.database, 'FILEDB');
      expect(config.user, 'app_user');
      expect(config.password, 'app_password');
      expect(config.integratedSecurity, isFalse);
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
      expect(p.equals(config.medialogDirectory!, medialog.path), isTrue);
      expect(p.equals(config.baseFilesDirectory!, baseFiles.path), isTrue);
      expect(p.equals(config.installDirectory, baseFiles.path), isTrue);
    });

    test('rejects missing server and database settings', () async {
      final directory = await Directory.systemTemp.createTemp('medialog-config-empty-');
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/AUTOMEDI.VER').writeAsString('''
[DBKERNEL]
ServerName=
DatabaseName=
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
