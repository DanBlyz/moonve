import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../services/password_service.dart';
import 'database_factory_init.dart';
import 'db_tables.dart';

/// Administrador central de la base de datos SQLite local de Moonve.
///
/// Implementa las 13 tablas aprobadas en `docs/02_Arquitectura/Modelo_de_Datos.md`,
/// los índices de rendimiento (incluyendo FEFO) y el seed inicial (`ADR-009`).
class DatabaseHelper {
  DatabaseHelper._([this._customPath]);

  /// Constructor dedicado para pruebas con SQLite en memoria o ruta aislada.
  @visibleForTesting
  factory DatabaseHelper.forTest({String path = inMemoryDatabasePath}) {
    return DatabaseHelper._(path);
  }

  static final DatabaseHelper instance = DatabaseHelper._();

  static const String _dbName = 'moonve.db';
  static const int _dbVersion = 1;

  /// Credenciales iniciales aprobadas en ADR-009 para el usuario raíz (`id = 1`).
  static const String defaultAdminUsername = 'admin';
  static const String defaultAdminPassword = 'Germinal2k26';

  final String? _customPath;
  Database? _database;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    initializeDatabaseFactory();
    final String dbPath;
    if (_customPath != null) {
      dbPath = _customPath;
    } else if (kIsWeb) {
      dbPath = _dbName;
    } else {
      final databasesPath = await getDatabasesPath();
      dbPath = p.join(databasesPath, _dbName);
    }

    return openDatabase(
      dbPath,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.transaction((txn) async {
      await _createTables(txn);
      await _createIndexes(txn);
      await _seedInitialData(txn);
    });
  }

  Future<void> _createTables(DatabaseExecutor db) async {
    // 1. sucursales (creada antes para permitir FK desde usuarios, cajas, lotes, ventas)
    await db.execute('''
      CREATE TABLE ${DbTables.sucursales} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombre TEXT NOT NULL,
        direccion TEXT NOT NULL,
        telefono TEXT,
        nit TEXT,
        ${AuditCols.ddlColumns}
      )
    ''');

    // 2. usuarios
    await db.execute('''
      CREATE TABLE ${DbTables.usuarios} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombres TEXT NOT NULL,
        apellido_paterno TEXT NOT NULL,
        apellido_materno TEXT,
        cedula TEXT NOT NULL UNIQUE,
        celular TEXT,
        nombre_usuario TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        sucursal_id INTEGER,
        huella_habilitada INTEGER NOT NULL DEFAULT 0,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (sucursal_id) REFERENCES ${DbTables.sucursales}(id)
      )
    ''');

    // 3. clientes
    await db.execute('''
      CREATE TABLE ${DbTables.clientes} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombres TEXT NOT NULL,
        apellido_paterno TEXT,
        apellido_materno TEXT,
        cedula_o_nit TEXT,
        celular TEXT,
        direccion TEXT,
        ${AuditCols.ddlColumns}
      )
    ''');

    // 4. marcas_proveedores
    await db.execute('''
      CREATE TABLE ${DbTables.marcasProveedores} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombre_marca TEXT NOT NULL,
        nombre_empresa TEXT NOT NULL,
        nombre_proveedor TEXT NOT NULL,
        celular TEXT,
        nit TEXT,
        direccion TEXT,
        correo TEXT,
        observaciones TEXT,
        ${AuditCols.ddlColumns}
      )
    ''');

    // 5. categorias
    await db.execute('''
      CREATE TABLE ${DbTables.categorias} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nombre TEXT NOT NULL UNIQUE,
        descripcion TEXT,
        color_hex TEXT,
        ${AuditCols.ddlColumns}
      )
    ''');

    // 6. productos
    await db.execute('''
      CREATE TABLE ${DbTables.productos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        codigo_barras TEXT,
        nombre TEXT NOT NULL,
        descripcion TEXT,
        marca_proveedor_id INTEGER NOT NULL,
        categoria_id INTEGER,
        unidad_medida TEXT NOT NULL DEFAULT 'UNIDAD',
        precio_compra REAL NOT NULL DEFAULT 0,
        precio_venta REAL NOT NULL DEFAULT 0,
        stock_actual REAL NOT NULL DEFAULT 0,
        stock_minimo REAL NOT NULL DEFAULT 0,
        imagen_path TEXT,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (marca_proveedor_id) REFERENCES ${DbTables.marcasProveedores}(id),
        FOREIGN KEY (categoria_id) REFERENCES ${DbTables.categorias}(id)
      )
    ''');

    // 7. lotes
    await db.execute('''
      CREATE TABLE ${DbTables.lotes} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        codigo_lote TEXT NOT NULL,
        producto_id INTEGER NOT NULL,
        sucursal_id INTEGER NOT NULL,
        fecha_compra TEXT NOT NULL,
        fecha_vencimiento TEXT,
        precio_compra REAL NOT NULL,
        precio_venta REAL NOT NULL,
        cantidad_inicial REAL NOT NULL,
        cantidad_disponible REAL NOT NULL,
        observaciones TEXT,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (producto_id) REFERENCES ${DbTables.productos}(id),
        FOREIGN KEY (sucursal_id) REFERENCES ${DbTables.sucursales}(id)
      )
    ''');

    // 8. movimientos (kardex de inventario por producto y lote)
    await db.execute('''
      CREATE TABLE ${DbTables.movimientos} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        producto_id INTEGER NOT NULL,
        lote_id INTEGER NOT NULL,
        sucursal_id INTEGER NOT NULL,
        tipo_movimiento TEXT NOT NULL,
        motivo TEXT NOT NULL,
        cantidad REAL NOT NULL,
        stock_anterior_lote REAL NOT NULL,
        stock_posterior_lote REAL NOT NULL,
        precio_compra_unitario REAL NOT NULL,
        precio_venta_unitario REAL,
        referencia_tipo TEXT,
        referencia_id INTEGER,
        fecha_movimiento TEXT NOT NULL,
        observaciones TEXT,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (producto_id) REFERENCES ${DbTables.productos}(id),
        FOREIGN KEY (lote_id) REFERENCES ${DbTables.lotes}(id),
        FOREIGN KEY (sucursal_id) REFERENCES ${DbTables.sucursales}(id)
      )
    ''');

    // 9. cajas
    await db.execute('''
      CREATE TABLE ${DbTables.cajas} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sucursal_id INTEGER NOT NULL,
        usuario_apertura_id INTEGER NOT NULL,
        fecha_apertura TEXT NOT NULL,
        monto_apertura_efectivo REAL NOT NULL,
        total_efectivo REAL NOT NULL DEFAULT 0,
        total_qr REAL NOT NULL DEFAULT 0,
        total_transferencia REAL NOT NULL DEFAULT 0,
        total_ingresos_manuales REAL NOT NULL DEFAULT 0,
        total_egresos_manuales REAL NOT NULL DEFAULT 0,
        monto_cierre_efectivo_esperado REAL NOT NULL DEFAULT 0,
        monto_cierre_total_esperado REAL NOT NULL DEFAULT 0,
        monto_cierre_real_efectivo REAL,
        diferencia_efectivo REAL,
        usuario_cierre_id INTEGER,
        fecha_cierre TEXT,
        estado TEXT NOT NULL DEFAULT 'ABIERTA',
        observaciones TEXT,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (sucursal_id) REFERENCES ${DbTables.sucursales}(id),
        FOREIGN KEY (usuario_apertura_id) REFERENCES ${DbTables.usuarios}(id),
        FOREIGN KEY (usuario_cierre_id) REFERENCES ${DbTables.usuarios}(id)
      )
    ''');

    // 10. ventas
    await db.execute('''
      CREATE TABLE ${DbTables.ventas} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        numero_recibo TEXT NOT NULL UNIQUE,
        caja_id INTEGER NOT NULL,
        sucursal_id INTEGER NOT NULL,
        cliente_id INTEGER,
        fecha_venta TEXT NOT NULL,
        subtotal REAL NOT NULL,
        descuento_global REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL,
        metodo_pago TEXT NOT NULL,
        monto_efectivo REAL NOT NULL DEFAULT 0,
        monto_qr REAL NOT NULL DEFAULT 0,
        monto_transferencia REAL NOT NULL DEFAULT 0,
        monto_recibido REAL,
        cambio_vuelto REAL NOT NULL DEFAULT 0,
        estado TEXT NOT NULL DEFAULT 'COMPLETADA',
        motivo_anulacion TEXT,
        observaciones TEXT,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (caja_id) REFERENCES ${DbTables.cajas}(id),
        FOREIGN KEY (sucursal_id) REFERENCES ${DbTables.sucursales}(id),
        FOREIGN KEY (cliente_id) REFERENCES ${DbTables.clientes}(id)
      )
    ''');

    // 11. movimientos_caja (libro financiero unificado vinculado a caja y venta)
    await db.execute('''
      CREATE TABLE ${DbTables.movimientosCaja} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        caja_id INTEGER NOT NULL,
        venta_id INTEGER,
        tipo TEXT NOT NULL,
        origen TEXT NOT NULL,
        metodo_pago TEXT NOT NULL,
        monto REAL NOT NULL,
        descripcion TEXT NOT NULL,
        fecha_movimiento TEXT NOT NULL,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (caja_id) REFERENCES ${DbTables.cajas}(id),
        FOREIGN KEY (venta_id) REFERENCES ${DbTables.ventas}(id)
      )
    ''');

    // 12. detalle_ventas
    await db.execute('''
      CREATE TABLE ${DbTables.detalleVentas} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        venta_id INTEGER NOT NULL,
        producto_id INTEGER NOT NULL,
        lote_id INTEGER NOT NULL,
        precio_compra_unitario REAL NOT NULL,
        precio_venta_unitario REAL NOT NULL,
        cantidad REAL NOT NULL,
        total REAL NOT NULL,
        ${AuditCols.ddlColumns},
        FOREIGN KEY (venta_id) REFERENCES ${DbTables.ventas}(id),
        FOREIGN KEY (producto_id) REFERENCES ${DbTables.productos}(id),
        FOREIGN KEY (lote_id) REFERENCES ${DbTables.lotes}(id)
      )
    ''');

    // 13. configuracion_app
    await db.execute('''
      CREATE TABLE ${DbTables.configuracionApp} (
        id INTEGER PRIMARY KEY,
        sucursal_activa_id INTEGER NOT NULL,
        moneda_simbolo TEXT NOT NULL DEFAULT 'Bs',
        prefijo_recibo TEXT NOT NULL DEFAULT 'REC-',
        ultimo_numero_recibo INTEGER NOT NULL DEFAULT 0,
        dias_alerta_vencimiento INTEGER NOT NULL DEFAULT 30,
        estrategia_lotes TEXT NOT NULL DEFAULT 'FEFO',
        ${AuditCols.ddlColumns},
        FOREIGN KEY (sucursal_activa_id) REFERENCES ${DbTables.sucursales}(id)
      )
    ''');
  }

  Future<void> _createIndexes(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX idx_productos_codigo_barras '
      'ON ${DbTables.productos}(codigo_barras)',
    );
    await db.execute(
      'CREATE INDEX idx_lotes_fefo '
      'ON ${DbTables.lotes}(producto_id, activo, cantidad_disponible, fecha_vencimiento, fecha_compra)',
    );
    await db.execute(
      'CREATE INDEX idx_movimientos_prod_lote '
      'ON ${DbTables.movimientos}(producto_id, lote_id, fecha_movimiento)',
    );
    await db.execute(
      'CREATE INDEX idx_movimientos_caja_caja_venta '
      'ON ${DbTables.movimientosCaja}(caja_id, venta_id, metodo_pago, fecha_movimiento)',
    );
    await db.execute(
      'CREATE INDEX idx_ventas_caja_fecha '
      'ON ${DbTables.ventas}(caja_id, fecha_venta, estado)',
    );
    await db.execute(
      'CREATE INDEX idx_detalle_ventas_venta_prod '
      'ON ${DbTables.detalleVentas}(venta_id, producto_id)',
    );
  }

  Future<void> _seedInitialData(DatabaseExecutor db) async {
    final now = DateTime.now().toIso8601String();
    final adminHash = PasswordService.hashPassword(defaultAdminPassword);

    // 1. Usuario administrador raíz (id = 1) sin sucursal aún para respetar FK.
    await db.insert(DbTables.usuarios, {
      'id': 1,
      'nombres': 'Administrador',
      'apellido_paterno': 'Principal',
      'apellido_materno': null,
      'cedula': '0000000',
      'celular': null,
      'nombre_usuario': defaultAdminUsername,
      'password_hash': adminHash,
      'sucursal_id': null,
      'huella_habilitada': 0,
      AuditCols.usuarioCreadorId: 1,
      AuditCols.fechaCreacion: now,
      AuditCols.activo: 1,
    });

    // 2. Sucursal principal inicial (id = 1).
    await db.insert(DbTables.sucursales, {
      'id': 1,
      'nombre': 'Sucursal Principal',
      'direccion': 'Dirección principal de la tienda',
      'telefono': null,
      'nit': null,
      AuditCols.usuarioCreadorId: 1,
      AuditCols.fechaCreacion: now,
      AuditCols.activo: 1,
    });

    // 3. Vincular usuario raíz a la sucursal principal.
    await db.update(
      DbTables.usuarios,
      {'sucursal_id': 1},
      where: 'id = ?',
      whereArgs: [1],
    );

    // 4. Cliente por defecto "Consumidor Final" (id = 1).
    await db.insert(DbTables.clientes, {
      'id': 1,
      'nombres': 'Consumidor Final',
      'apellido_paterno': null,
      'apellido_materno': null,
      'cedula_o_nit': '0',
      'celular': null,
      'direccion': null,
      AuditCols.usuarioCreadorId: 1,
      AuditCols.fechaCreacion: now,
      AuditCols.activo: 1,
    });

    // 5. Configuración inicial de la app (Bs, FEFO, REC-).
    await db.insert(DbTables.configuracionApp, {
      'id': 1,
      'sucursal_activa_id': 1,
      'moneda_simbolo': 'Bs',
      'prefijo_recibo': 'REC-',
      'ultimo_numero_recibo': 0,
      'dias_alerta_vencimiento': 30,
      'estrategia_lotes': 'FEFO',
      AuditCols.usuarioCreadorId: 1,
      AuditCols.fechaCreacion: now,
      AuditCols.activo: 1,
    });
  }

  /// Cierra la conexión actual (útil en pruebas o reinicio controlado).
  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
