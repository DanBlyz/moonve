import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/models/audit_fields.dart';
import '../domain/catalogos_models.dart';

/// Excepción controlada para reglas de negocio en catálogos y configuración.
class CatalogosException implements Exception {
  const CatalogosException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repositorio SQLite del Módulo 06 — Catálogos y Administración.
///
/// Aplica auditoría universal y borrado lógico en todas las entidades (`ADR-002`).
class CatalogosRepository {
  CatalogosRepository({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  // ===========================================================================
  // 1. SUCURSALES
  // ===========================================================================

  Future<List<SucursalModel>> listSucursales({String? query}) async {
    final db = await _db;
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;

    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      rows = await db.query(
        DbTables.sucursales,
        where:
            '${AuditCols.activo} = 1 AND ('
            'LOWER(nombre) LIKE ? OR LOWER(direccion) LIKE ? OR '
            "LOWER(COALESCE(nit, '')) LIKE ?)",
        whereArgs: [like, like, like],
        orderBy: 'id ASC',
      );
    } else {
      rows = await db.query(
        DbTables.sucursales,
        where: '${AuditCols.activo} = 1',
        orderBy: 'id ASC',
      );
    }
    return rows.map(SucursalModel.fromMap).toList();
  }

  Future<SucursalModel> createSucursal({
    required int actorUserId,
    required String nombre,
    required String direccion,
    String? telefono,
    String? nit,
  }) async {
    if (actorUserId != 1) {
      throw const CatalogosException(
        'Solo el usuario administrador inicial (id = 1) puede registrar sucursales.',
      );
    }
    final cleanNombre = nombre.trim();
    final cleanDireccion = direccion.trim();
    if (cleanNombre.isEmpty || cleanDireccion.isEmpty) {
      throw const CatalogosException(
        'El nombre y la dirección de la sucursal son obligatorios.',
      );
    }

    final db = await _db;
    final id = await db.insert(DbTables.sucursales, {
      'nombre': cleanNombre,
      'direccion': cleanDireccion,
      'telefono': _nullIfBlank(telefono),
      'nit': _nullIfBlank(nit),
      ...AuditFields.createMap(actorUserId),
    });

    final rows = await db.query(
      DbTables.sucursales,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return SucursalModel.fromMap(rows.first);
  }

  Future<SucursalModel> updateSucursal({
    required int actorUserId,
    required int id,
    required String nombre,
    required String direccion,
    String? telefono,
    String? nit,
  }) async {
    if (actorUserId != 1) {
      throw const CatalogosException(
        'Solo el usuario administrador inicial (id = 1) puede modificar sucursales.',
      );
    }
    final cleanNombre = nombre.trim();
    final cleanDireccion = direccion.trim();
    if (cleanNombre.isEmpty || cleanDireccion.isEmpty) {
      throw const CatalogosException(
        'El nombre y la dirección de la sucursal son obligatorios.',
      );
    }

    final db = await _db;
    await db.update(
      DbTables.sucursales,
      {
        'nombre': cleanNombre,
        'direccion': cleanDireccion,
        'telefono': _nullIfBlank(telefono),
        'nit': _nullIfBlank(nit),
        ...AuditFields.updateMap(actorUserId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );

    final rows = await db.query(
      DbTables.sucursales,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const CatalogosException('Sucursal no encontrada.');
    }
    return SucursalModel.fromMap(rows.first);
  }

  Future<void> softDeleteSucursal({
    required int actorUserId,
    required int id,
  }) async {
    if (actorUserId != 1) {
      throw const CatalogosException(
        'Solo el usuario administrador inicial (id = 1) puede eliminar sucursales.',
      );
    }
    final config = await getConfiguracion();
    if (config.sucursalActivaId == id) {
      throw const CatalogosException(
        'No puedes eliminar la sucursal activa. Cambia primero la sucursal activa en Configuración.',
      );
    }
    final db = await _db;
    await db.update(
      DbTables.sucursales,
      AuditFields.softDeleteMap(actorUserId),
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // 2. CLIENTES
  // ===========================================================================

  Future<List<ClienteModel>> listClientes({String? query}) async {
    final db = await _db;
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;

    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      rows = await db.query(
        DbTables.clientes,
        where:
            '${AuditCols.activo} = 1 AND ('
            'LOWER(nombres) LIKE ? OR '
            "LOWER(COALESCE(apellido_paterno, '')) LIKE ? OR "
            "LOWER(COALESCE(apellido_materno, '')) LIKE ? OR "
            "LOWER(COALESCE(cedula_o_nit, '')) LIKE ? OR "
            "LOWER(COALESCE(celular, '')) LIKE ?)",
        whereArgs: [like, like, like, like, like],
        orderBy: 'id ASC',
      );
    } else {
      rows = await db.query(
        DbTables.clientes,
        where: '${AuditCols.activo} = 1',
        orderBy: 'id ASC',
      );
    }
    return rows.map(ClienteModel.fromMap).toList();
  }

  Future<ClienteModel> createCliente({
    required int actorUserId,
    required String nombres,
    String? apellidoPaterno,
    String? apellidoMaterno,
    String? cedulaONit,
    String? celular,
    String? direccion,
  }) async {
    final cleanNombres = nombres.trim();
    if (cleanNombres.isEmpty) {
      throw const CatalogosException('El nombre del cliente es obligatorio.');
    }

    final db = await _db;
    final id = await db.insert(DbTables.clientes, {
      'nombres': cleanNombres,
      'apellido_paterno': _nullIfBlank(apellidoPaterno),
      'apellido_materno': _nullIfBlank(apellidoMaterno),
      'cedula_o_nit': _nullIfBlank(cedulaONit),
      'celular': _nullIfBlank(celular),
      'direccion': _nullIfBlank(direccion),
      ...AuditFields.createMap(actorUserId),
    });

    final rows = await db.query(
      DbTables.clientes,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return ClienteModel.fromMap(rows.first);
  }

  Future<ClienteModel> updateCliente({
    required int actorUserId,
    required int id,
    required String nombres,
    String? apellidoPaterno,
    String? apellidoMaterno,
    String? cedulaONit,
    String? celular,
    String? direccion,
  }) async {
    final cleanNombres = nombres.trim();
    if (cleanNombres.isEmpty) {
      throw const CatalogosException('El nombre del cliente es obligatorio.');
    }

    final db = await _db;
    await db.update(
      DbTables.clientes,
      {
        'nombres': cleanNombres,
        'apellido_paterno': _nullIfBlank(apellidoPaterno),
        'apellido_materno': _nullIfBlank(apellidoMaterno),
        'cedula_o_nit': _nullIfBlank(cedulaONit),
        'celular': _nullIfBlank(celular),
        'direccion': _nullIfBlank(direccion),
        ...AuditFields.updateMap(actorUserId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );

    final rows = await db.query(
      DbTables.clientes,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const CatalogosException('Cliente no encontrado.');
    }
    return ClienteModel.fromMap(rows.first);
  }

  Future<void> softDeleteCliente({
    required int actorUserId,
    required int id,
  }) async {
    if (id == 1) {
      throw const CatalogosException(
        'No se puede eliminar el cliente base "Consumidor Final".',
      );
    }
    final db = await _db;
    await db.update(
      DbTables.clientes,
      AuditFields.softDeleteMap(actorUserId),
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // 3. MARCAS - PROVEEDORES
  // ===========================================================================

  Future<List<MarcaProveedorModel>> listMarcasProveedores({
    String? query,
  }) async {
    final db = await _db;
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;

    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      rows = await db.query(
        DbTables.marcasProveedores,
        where:
            '${AuditCols.activo} = 1 AND ('
            'LOWER(nombre_marca) LIKE ? OR '
            'LOWER(nombre_empresa) LIKE ? OR '
            'LOWER(nombre_proveedor) LIKE ? OR '
            "LOWER(COALESCE(nit, '')) LIKE ?)",
        whereArgs: [like, like, like, like],
        orderBy: 'nombre_marca ASC',
      );
    } else {
      rows = await db.query(
        DbTables.marcasProveedores,
        where: '${AuditCols.activo} = 1',
        orderBy: 'nombre_marca ASC',
      );
    }
    return rows.map(MarcaProveedorModel.fromMap).toList();
  }

  Future<MarcaProveedorModel> createMarcaProveedor({
    required int actorUserId,
    required String nombreMarca,
    required String nombreEmpresa,
    required String nombreProveedor,
    String? celular,
    String? nit,
    String? direccion,
    String? correo,
    String? observaciones,
  }) async {
    if (nombreMarca.trim().isEmpty ||
        nombreEmpresa.trim().isEmpty ||
        nombreProveedor.trim().isEmpty) {
      throw const CatalogosException(
        'Marca, nombre de empresa y nombre de proveedor son obligatorios.',
      );
    }

    final db = await _db;
    final id = await db.insert(DbTables.marcasProveedores, {
      'nombre_marca': nombreMarca.trim(),
      'nombre_empresa': nombreEmpresa.trim(),
      'nombre_proveedor': nombreProveedor.trim(),
      'celular': _nullIfBlank(celular),
      'nit': _nullIfBlank(nit),
      'direccion': _nullIfBlank(direccion),
      'correo': _nullIfBlank(correo),
      'observaciones': _nullIfBlank(observaciones),
      ...AuditFields.createMap(actorUserId),
    });

    final rows = await db.query(
      DbTables.marcasProveedores,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return MarcaProveedorModel.fromMap(rows.first);
  }

  Future<MarcaProveedorModel> updateMarcaProveedor({
    required int actorUserId,
    required int id,
    required String nombreMarca,
    required String nombreEmpresa,
    required String nombreProveedor,
    String? celular,
    String? nit,
    String? direccion,
    String? correo,
    String? observaciones,
  }) async {
    if (nombreMarca.trim().isEmpty ||
        nombreEmpresa.trim().isEmpty ||
        nombreProveedor.trim().isEmpty) {
      throw const CatalogosException(
        'Marca, nombre de empresa y nombre de proveedor son obligatorios.',
      );
    }

    final db = await _db;
    await db.update(
      DbTables.marcasProveedores,
      {
        'nombre_marca': nombreMarca.trim(),
        'nombre_empresa': nombreEmpresa.trim(),
        'nombre_proveedor': nombreProveedor.trim(),
        'celular': _nullIfBlank(celular),
        'nit': _nullIfBlank(nit),
        'direccion': _nullIfBlank(direccion),
        'correo': _nullIfBlank(correo),
        'observaciones': _nullIfBlank(observaciones),
        ...AuditFields.updateMap(actorUserId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );

    final rows = await db.query(
      DbTables.marcasProveedores,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const CatalogosException('Marca - Proveedor no encontrado.');
    }
    return MarcaProveedorModel.fromMap(rows.first);
  }

  Future<void> softDeleteMarcaProveedor({
    required int actorUserId,
    required int id,
  }) async {
    final db = await _db;
    await db.update(
      DbTables.marcasProveedores,
      AuditFields.softDeleteMap(actorUserId),
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // 4. CATEGORÍAS
  // ===========================================================================

  Future<List<CategoriaModel>> listCategorias({String? query}) async {
    final db = await _db;
    final trimmed = query?.trim();
    final List<Map<String, Object?>> rows;

    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      rows = await db.query(
        DbTables.categorias,
        where:
            '${AuditCols.activo} = 1 AND ('
            "LOWER(nombre) LIKE ? OR LOWER(COALESCE(descripcion, '')) LIKE ?)",
        whereArgs: [like, like],
        orderBy: 'nombre ASC',
      );
    } else {
      rows = await db.query(
        DbTables.categorias,
        where: '${AuditCols.activo} = 1',
        orderBy: 'nombre ASC',
      );
    }
    return rows.map(CategoriaModel.fromMap).toList();
  }

  Future<CategoriaModel> createCategoria({
    required int actorUserId,
    required String nombre,
    String? descripcion,
    String? colorHex,
  }) async {
    final cleanNombre = nombre.trim();
    if (cleanNombre.isEmpty) {
      throw const CatalogosException('El nombre de la categoría es obligatorio.');
    }

    final db = await _db;
    final existing = await db.query(
      DbTables.categorias,
      columns: ['id', AuditCols.activo],
      where: 'LOWER(nombre) = ?',
      whereArgs: [cleanNombre.toLowerCase()],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final existingId = existing.first['id'] as int;
      final isActive = (existing.first[AuditCols.activo] as int) == 1;
      if (isActive) {
        throw const CatalogosException(
          'Ya existe una categoría con ese nombre.',
        );
      }
      // Reactivar categoría eliminada lógicamente respetando restricción UNIQUE.
      await db.update(
        DbTables.categorias,
        {
          'nombre': cleanNombre,
          'descripcion': _nullIfBlank(descripcion),
          'color_hex': _nullIfBlank(colorHex),
          AuditCols.activo: 1,
          AuditCols.usuarioEliminadorId: null,
          AuditCols.fechaEliminacion: null,
          ...AuditFields.updateMap(actorUserId),
        },
        where: 'id = ?',
        whereArgs: [existingId],
      );
      final reactivated = await db.query(
        DbTables.categorias,
        where: 'id = ?',
        whereArgs: [existingId],
        limit: 1,
      );
      return CategoriaModel.fromMap(reactivated.first);
    }

    final id = await db.insert(DbTables.categorias, {
      'nombre': cleanNombre,
      'descripcion': _nullIfBlank(descripcion),
      'color_hex': _nullIfBlank(colorHex),
      ...AuditFields.createMap(actorUserId),
    });

    final rows = await db.query(
      DbTables.categorias,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return CategoriaModel.fromMap(rows.first);
  }

  Future<CategoriaModel> updateCategoria({
    required int actorUserId,
    required int id,
    required String nombre,
    String? descripcion,
    String? colorHex,
  }) async {
    final cleanNombre = nombre.trim();
    if (cleanNombre.isEmpty) {
      throw const CatalogosException('El nombre de la categoría es obligatorio.');
    }

    final db = await _db;
    final duplicate = await db.query(
      DbTables.categorias,
      columns: ['id'],
      where: 'LOWER(nombre) = ? AND id != ?',
      whereArgs: [cleanNombre.toLowerCase(), id],
      limit: 1,
    );
    if (duplicate.isNotEmpty) {
      throw const CatalogosException('Ya existe otra categoría con ese nombre.');
    }

    await db.update(
      DbTables.categorias,
      {
        'nombre': cleanNombre,
        'descripcion': _nullIfBlank(descripcion),
        'color_hex': _nullIfBlank(colorHex),
        ...AuditFields.updateMap(actorUserId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );

    final rows = await db.query(
      DbTables.categorias,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const CatalogosException('Categoría no encontrada.');
    }
    return CategoriaModel.fromMap(rows.first);
  }

  Future<void> softDeleteCategoria({
    required int actorUserId,
    required int id,
  }) async {
    final db = await _db;
    await db.update(
      DbTables.categorias,
      AuditFields.softDeleteMap(actorUserId),
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );
  }

  // ===========================================================================
  // 5. CONFIGURACIÓN LOCAL DE TIENDA
  // ===========================================================================

  Future<ConfiguracionAppModel> getConfiguracion() async {
    final db = await _db;
    final rows = await db.query(
      DbTables.configuracionApp,
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const CatalogosException(
        'Configuración inicial no encontrada en SQLite.',
      );
    }
    return ConfiguracionAppModel.fromMap(rows.first);
  }

  Future<ConfiguracionAppModel> updateConfiguracion({
    required int actorUserId,
    required int sucursalActivaId,
    required String prefijoRecibo,
    required int diasAlertaVencimiento,
  }) async {
    final cleanPrefijo = prefijoRecibo.trim().toUpperCase();
    if (cleanPrefijo.isEmpty) {
      throw const CatalogosException('El prefijo de recibo es obligatorio.');
    }
    if (diasAlertaVencimiento < 1 || diasAlertaVencimiento > 365) {
      throw const CatalogosException(
        'Los días de alerta deben estar entre 1 y 365.',
      );
    }

    final db = await _db;
    final sucursal = await db.query(
      DbTables.sucursales,
      columns: ['id'],
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [sucursalActivaId],
      limit: 1,
    );
    if (sucursal.isEmpty) {
      throw const CatalogosException('La sucursal seleccionada no está activa.');
    }

    await db.update(
      DbTables.configuracionApp,
      {
        'sucursal_activa_id': sucursalActivaId,
        'prefijo_recibo': cleanPrefijo,
        'dias_alerta_vencimiento': diasAlertaVencimiento,
        ...AuditFields.updateMap(actorUserId),
      },
      where: 'id = 1',
    );
    return getConfiguracion();
  }

  String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
