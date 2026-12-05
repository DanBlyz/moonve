import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/models/audit_fields.dart';
import '../../../core/services/password_service.dart';
import '../domain/usuario_model.dart';

/// Excepción controlada para errores de negocio en autenticación y usuarios.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repositorio SQLite para autenticación y administración de usuarios.
class AuthRepository {
  AuthRepository({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  /// Autentica un usuario activo mediante `nombre_usuario` y contraseña.
  Future<UsuarioModel?> loginWithCredentials({
    required String username,
    required String password,
  }) async {
    final db = await _db;
    final cleanUsername = username.trim().toLowerCase();
    if (cleanUsername.isEmpty || password.isEmpty) return null;

    final rows = await db.query(
      DbTables.usuarios,
      where: 'LOWER(nombre_usuario) = ? AND ${AuditCols.activo} = 1',
      whereArgs: [cleanUsername],
      limit: 1,
    );

    if (rows.isEmpty) return null;
    final row = rows.first;
    final storedHash = row['password_hash'] as String;
    if (!PasswordService.verifyPassword(password, storedHash)) {
      return null;
    }
    return UsuarioModel.fromMap(row);
  }

  /// Obtiene un usuario activo por ID (utilizado al validar huella digital).
  Future<UsuarioModel?> getActiveUserById(int userId) async {
    final db = await _db;
    final rows = await db.query(
      DbTables.usuarios,
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return UsuarioModel.fromMap(rows.first);
  }

  /// Lista todos los usuarios activos, con filtro opcional por nombre, usuario o cédula.
  Future<List<UsuarioModel>> listUsers({String? query}) async {
    final db = await _db;
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;

    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      rows = await db.query(
        DbTables.usuarios,
        where:
            '${AuditCols.activo} = 1 AND ('
            'LOWER(nombres) LIKE ? OR '
            'LOWER(apellido_paterno) LIKE ? OR '
            "LOWER(COALESCE(apellido_materno, '')) LIKE ? OR "
            'LOWER(nombre_usuario) LIKE ? OR '
            'LOWER(cedula) LIKE ?)',
        whereArgs: [like, like, like, like, like],
        orderBy: 'id ASC',
      );
    } else {
      rows = await db.query(
        DbTables.usuarios,
        where: '${AuditCols.activo} = 1',
        orderBy: 'id ASC',
      );
    }

    return rows.map(UsuarioModel.fromMap).toList();
  }

  /// Lista las sucursales activas para asignar al registrar/editar un usuario.
  Future<List<SucursalOption>> listActiveSucursales() async {
    final db = await _db;
    final rows = await db.query(
      DbTables.sucursales,
      columns: ['id', 'nombre'],
      where: '${AuditCols.activo} = 1',
      orderBy: 'id ASC',
    );
    return rows
        .map(
          (r) => SucursalOption(
            id: r['id'] as int,
            nombre: r['nombre'] as String,
          ),
        )
        .toList();
  }

  /// Registra un nuevo usuario. Regla estricta: solo `actorUserId == 1`.
  Future<UsuarioModel> createUser({
    required int actorUserId,
    required String nombres,
    required String apellidoPaterno,
    String? apellidoMaterno,
    required String cedula,
    String? celular,
    required String nombreUsuario,
    required String password,
    int? sucursalId,
  }) async {
    if (actorUserId != 1) {
      throw const AuthException(
        'Solo el usuario administrador inicial (id = 1) puede registrar usuarios.',
      );
    }

    final cleanUsername = nombreUsuario.trim();
    final cleanCedula = cedula.trim();
    if (cleanUsername.isEmpty) {
      throw const AuthException('El nombre de usuario es obligatorio.');
    }
    if (password.length < 4) {
      throw const AuthException(
        'La contraseña debe tener al menos 4 caracteres.',
      );
    }

    final db = await _db;
    await _ensureUniqueFields(
      db,
      username: cleanUsername,
      cedula: cleanCedula,
    );

    final data = <String, Object?>{
      'nombres': nombres.trim(),
      'apellido_paterno': apellidoPaterno.trim(),
      'apellido_materno': _nullIfBlank(apellidoMaterno),
      'cedula': cleanCedula,
      'celular': _nullIfBlank(celular),
      'nombre_usuario': cleanUsername,
      'password_hash': PasswordService.hashPassword(password),
      'sucursal_id': sucursalId,
      'huella_habilitada': 0,
      ...AuditFields.createMap(actorUserId),
    };

    final insertedId = await db.insert(DbTables.usuarios, data);
    final created = await getActiveUserById(insertedId);
    if (created == null) {
      throw const AuthException('No se pudo recuperar el usuario creado.');
    }
    return created;
  }

  /// Actualiza datos de un usuario existente. Solo autorizado para `actorUserId == 1`.
  Future<UsuarioModel> updateUser({
    required int actorUserId,
    required int targetUserId,
    required String nombres,
    required String apellidoPaterno,
    String? apellidoMaterno,
    required String cedula,
    String? celular,
    required String nombreUsuario,
    String? newPassword,
    int? sucursalId,
  }) async {
    if (actorUserId != 1) {
      throw const AuthException(
        'Solo el usuario administrador inicial (id = 1) puede modificar usuarios.',
      );
    }

    final cleanUsername = nombreUsuario.trim();
    final cleanCedula = cedula.trim();
    if (newPassword != null && newPassword.isNotEmpty && newPassword.length < 4) {
      throw const AuthException(
        'La nueva contraseña debe tener al menos 4 caracteres.',
      );
    }

    final db = await _db;
    await _ensureUniqueFields(
      db,
      username: cleanUsername,
      cedula: cleanCedula,
      excludeUserId: targetUserId,
    );

    final data = <String, Object?>{
      'nombres': nombres.trim(),
      'apellido_paterno': apellidoPaterno.trim(),
      'apellido_materno': _nullIfBlank(apellidoMaterno),
      'cedula': cleanCedula,
      'celular': _nullIfBlank(celular),
      'nombre_usuario': cleanUsername,
      'sucursal_id': sucursalId,
      ...AuditFields.updateMap(actorUserId),
    };

    if (newPassword != null && newPassword.isNotEmpty) {
      data['password_hash'] = PasswordService.hashPassword(newPassword);
    }

    await db.update(
      DbTables.usuarios,
      data,
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [targetUserId],
    );

    final updated = await getActiveUserById(targetUserId);
    if (updated == null) {
      throw const AuthException('Usuario no encontrado.');
    }
    return updated;
  }

  /// Realiza borrado lógico de un usuario (prohibido eliminar al usuario raíz `id = 1`).
  Future<void> softDeleteUser({
    required int actorUserId,
    required int targetUserId,
  }) async {
    if (actorUserId != 1) {
      throw const AuthException(
        'Solo el usuario administrador inicial (id = 1) puede eliminar usuarios.',
      );
    }
    if (targetUserId == 1) {
      throw const AuthException(
        'No se puede eliminar al usuario administrador inicial (id = 1).',
      );
    }

    final db = await _db;
    await db.update(
      DbTables.usuarios,
      {
        'huella_habilitada': 0,
        ...AuditFields.softDeleteMap(actorUserId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [targetUserId],
    );
  }

  /// Permite al usuario autenticado cambiar su propia contraseña.
  Future<void> changeOwnPassword({
    required int userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.length < 4) {
      throw const AuthException(
        'La nueva contraseña debe tener al menos 4 caracteres.',
      );
    }
    final db = await _db;
    final rows = await db.query(
      DbTables.usuarios,
      columns: ['password_hash'],
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const AuthException('Usuario no encontrado.');
    }
    final storedHash = rows.first['password_hash'] as String;
    if (!PasswordService.verifyPassword(currentPassword, storedHash)) {
      throw const AuthException('La contraseña actual es incorrecta.');
    }

    await db.update(
      DbTables.usuarios,
      {
        'password_hash': PasswordService.hashPassword(newPassword),
        ...AuditFields.updateMap(userId),
      },
      where: 'id = ?',
      whereArgs: [userId],
    );
  }

  /// Actualiza la bandera `huella_habilitada` en SQLite con auditoría.
  Future<void> setBiometricEnabled({
    required int userId,
    required bool enabled,
  }) async {
    final db = await _db;
    await db.update(
      DbTables.usuarios,
      {
        'huella_habilitada': enabled ? 1 : 0,
        ...AuditFields.updateMap(userId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [userId],
    );
  }

  Future<void> _ensureUniqueFields(
    Database db, {
    required String username,
    required String cedula,
    int? excludeUserId,
  }) async {
    final excludeClause = excludeUserId != null ? ' AND id != ?' : '';
    final usernameArgs = <Object?>[
      username.toLowerCase(),
      ?excludeUserId,
    ];
    final existingUser = await db.query(
      DbTables.usuarios,
      columns: ['id'],
      where: 'LOWER(nombre_usuario) = ?$excludeClause',
      whereArgs: usernameArgs,
      limit: 1,
    );
    if (existingUser.isNotEmpty) {
      throw const AuthException('Ya existe un usuario con ese nombre de usuario.');
    }

    final cedulaArgs = <Object?>[
      cedula.toLowerCase(),
      ?excludeUserId,
    ];
    final existingCedula = await db.query(
      DbTables.usuarios,
      columns: ['id'],
      where: 'LOWER(cedula) = ?$excludeClause',
      whereArgs: cedulaArgs,
      limit: 1,
    );
    if (existingCedula.isNotEmpty) {
      throw const AuthException('Ya existe un usuario con esa cédula.');
    }
  }

  String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
