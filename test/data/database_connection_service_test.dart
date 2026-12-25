import 'package:flutter_test/flutter_test.dart';
import 'package:medialog_pdf_creator/medialog_pdf_creator.dart';

void main() {
  group('DatabaseConnectionService validation', () {
    const service = DatabaseConnectionService();

    test('requires server and database', () async {
      await expectLater(
        service.testConnection(
          server: '',
          database: '',
          integratedSecurity: false,
          user: 'user',
          password: 'password',
        ),
        throwsA(isA<DatabaseConnectionException>()),
      );
    });

    test('requires a password for SQL authentication', () async {
      await expectLater(
        service.testConnection(
          server: 'SQLHOST',
          database: 'CLINIC',
          integratedSecurity: false,
          user: 'user',
          password: '',
        ),
        throwsA(isA<DatabaseConnectionException>()),
      );
    });

    test('requires a login for SQL authentication', () async {
      await expectLater(
        service.testConnection(
          server: 'SQLHOST',
          database: 'CLINIC',
          integratedSecurity: false,
          user: '',
          password: 'password',
        ),
        throwsA(isA<DatabaseConnectionException>()),
      );
    });
  });
}
