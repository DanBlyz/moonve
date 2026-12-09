import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/auth/data/auth_repository.dart';

void main() {
  late DatabaseHelper dbHelper;
  late AuthRepository repo;

  setUp(() {
    dbHelper = DatabaseHelper.forTest();
    repo = AuthRepository(dbHelper: dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('AuthRepository con SQLite real (FFI)', () {
    test('crea el seed inicial y permite login con credenciales por defecto', () async {
      final admin = await repo.loginWithCredentials(
        username: DatabaseHelper.defaultAdminUsername,
        password: DatabaseHelper.defaultAdminPassword,
      );

      expect(admin, isNotNull);
      expect(admin!.id, 1);
      expect(admin.isRootAdmin, isTrue);
      expect(admin.sucursalId, 1);

      final wrong = await repo.loginWithCredentials(
        username: 'admin',
        password: 'otra_clave',
      );
      expect(wrong, isNull);
    });

    test('solo id = 1 puede registrar, editar y eliminar usuarios', () async {
      final created = await repo.createUser(
        actorUserId: 1,
        nombres: 'María',
        apellidoPaterno: 'López',
        apellidoMaterno: 'Quispe',
        cedula: '7654321',
        celular: '70012345',
        nombreUsuario: 'maria',
        password: 'clave123',
        sucursalId: 1,
      );

      expect(created.id, 2);
      expect(created.isRootAdmin, isFalse);
      expect(created.audit.usuarioCreadorId, 1);

      // El usuario recién creado puede iniciar sesión y aparecer en búsquedas.
      final logged = await repo.loginWithCredentials(
        username: 'maria',
        password: 'clave123',
      );
      expect(logged?.id, created.id);
      final search = await repo.listUsers(query: 'Quispe');
      expect(search.length, 1);

      // Un usuario con id != 1 NO puede crear usuarios.
      await expectLater(
        repo.createUser(
          actorUserId: created.id,
          nombres: 'Otro',
          apellidoPaterno: 'Usuario',
          cedula: '9999999',
          nombreUsuario: 'otro',
          password: 'clave123',
        ),
        throwsA(isA<AuthException>()),
      );

      // No se puede eliminar al usuario raíz id = 1.
      await expectLater(
        repo.softDeleteUser(actorUserId: 1, targetUserId: 1),
        throwsA(isA<AuthException>()),
      );

      // Borrado lógico de usuario 2 impide que vuelva a iniciar sesión.
      await repo.softDeleteUser(actorUserId: 1, targetUserId: created.id);
      final afterDelete = await repo.loginWithCredentials(
        username: 'maria',
        password: 'clave123',
      );
      expect(afterDelete, isNull);
    });

    test('permite cambiar contraseña propia validando la actual', () async {
      await expectLater(
        repo.changeOwnPassword(
          userId: 1,
          currentPassword: 'incorrecta',
          newPassword: 'nueva1234',
        ),
        throwsA(isA<AuthException>()),
      );

      await repo.changeOwnPassword(
        userId: 1,
        currentPassword: DatabaseHelper.defaultAdminPassword,
        newPassword: 'nueva1234',
      );

      final logged = await repo.loginWithCredentials(
        username: 'admin',
        password: 'nueva1234',
      );
      expect(logged?.id, 1);
    });
  });
}
