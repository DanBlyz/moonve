import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/models/audit_fields.dart';
import '../../../core/utils/formatters.dart';
import '../domain/inventario_models.dart';

/// Excepción controlada para reglas de negocio de inventario, lotes y FEFO.
class InventarioException implements Exception {
  const InventarioException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repositorio SQLite del Módulo 03 — Ingresos, Salidas (Lotes y Movimientos).
///
/// Implementa:
/// - Ingreso transaccional de lotes actualizando automáticamente `precio_compra`,
///   `precio_venta` y `stock_actual` en `productos` (`ADR-004`).
/// - Salidas manuales sin stock negativo.
/// - Motor transaccional **FEFO** reutilizable por el Módulo 04 (Ventas).
class InventarioRepository {
  InventarioRepository({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  static const String _lotesSelect = '''
    SELECT
      l.*,
      p.nombre AS producto_nombre,
      p.codigo_barras AS producto_codigo_barras,
      p.unidad_medida AS unidad_medida,
      mp.nombre_marca AS marca_nombre
    FROM ${DbTables.lotes} l
    INNER JOIN ${DbTables.productos} p ON p.id = l.producto_id
    LEFT JOIN ${DbTables.marcasProveedores} mp ON mp.id = p.marca_proveedor_id
  ''';

  static const String _movimientosSelect = '''
    SELECT
      m.*,
      p.nombre AS producto_nombre,
      l.codigo_lote AS codigo_lote,
      u.nombre_usuario AS usuario_nombre
    FROM ${DbTables.movimientos} m
    INNER JOIN ${DbTables.productos} p ON p.id = m.producto_id
    INNER JOIN ${DbTables.lotes} l ON l.id = m.lote_id
    LEFT JOIN ${DbTables.usuarios} u ON u.id = m.usuario_creador_id
  ''';

  /// Genera un código de lote legible sugerido (`LOT-YYYYMMDD-XXX`).
  Future<String> generarCodigoLote({DateTime? fecha}) async {
    final db = await _db;
    final date = fecha ?? DateTime.now();
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    final prefix = 'LOT-$y$m$d-';

    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM ${DbTables.lotes} '
      'WHERE codigo_lote LIKE ?',
      ['$prefix%'],
    );
    final count = (rows.first['total'] as int?) ?? 0;
    return '$prefix${(count + 1).toString().padLeft(3, '0')}';
  }

  /// Registra un ingreso de lote de forma atómica:
  /// 1. Crea el registro en `lotes`.
  /// 2. Actualiza automáticamente `precio_compra`, `precio_venta` y `stock_actual`
  ///    en `productos` (`RN-401`, `ADR-004`).
  /// 3. Registra el movimiento `INGRESO` (`COMPRA_LOTE`) en `movimientos`.
  Future<LoteModel> registrarIngresoLote({
    required int actorUserId,
    required int productoId,
    int? sucursalId,
    String? codigoLote,
    required DateTime fechaCompra,
    DateTime? fechaVencimiento,
    required double precioCompra,
    required double precioVenta,
    required double cantidad,
    String? observaciones,
  }) async {
    if (cantidad <= 0) {
      throw const InventarioException('La cantidad ingresada debe ser mayor a 0.');
    }
    if (precioCompra < 0 || precioVenta < 0) {
      throw const InventarioException(
        'El precio de compra y precio de venta no pueden ser negativos.',
      );
    }

    final db = await _db;
    final resolvedSucursalId = sucursalId ?? await _getSucursalActivaId(db);
    final resolvedCodigoLote = (codigoLote != null && codigoLote.trim().isNotEmpty)
        ? codigoLote.trim()
        : await generarCodigoLote(fecha: fechaCompra);

    final roundedCompra = MoonveFormatters.roundMoney(precioCompra);
    final roundedVenta = MoonveFormatters.roundMoney(precioVenta);
    final now = DateTime.now();

    final loteId = await db.transaction<int>((txn) async {
      // Verificar que el producto exista y esté activo.
      final prodRows = await txn.query(
        DbTables.productos,
        columns: ['id'],
        where: 'id = ? AND ${AuditCols.activo} = 1',
        whereArgs: [productoId],
        limit: 1,
      );
      if (prodRows.isEmpty) {
        throw const InventarioException('El producto seleccionado no existe o fue eliminado.');
      }

      // 1. Insertar lote.
      final newLoteId = await txn.insert(DbTables.lotes, {
        'codigo_lote': resolvedCodigoLote,
        'producto_id': productoId,
        'sucursal_id': resolvedSucursalId,
        'fecha_compra': fechaCompra.toIso8601String(),
        'fecha_vencimiento': fechaVencimiento?.toIso8601String(),
        'precio_compra': roundedCompra,
        'precio_venta': roundedVenta,
        'cantidad_inicial': cantidad,
        'cantidad_disponible': cantidad,
        'observaciones': _nullIfBlank(observaciones),
        ...AuditFields.createMap(actorUserId, now: now),
      });

      // 2. Registrar movimiento de ingreso en kardex.
      await txn.insert(DbTables.movimientos, {
        'producto_id': productoId,
        'lote_id': newLoteId,
        'sucursal_id': resolvedSucursalId,
        'tipo_movimiento': TiposMovimiento.ingreso,
        'motivo': MotivosMovimiento.compraLote,
        'cantidad': cantidad,
        'stock_anterior_lote': 0,
        'stock_posterior_lote': cantidad,
        'precio_compra_unitario': roundedCompra,
        'precio_venta_unitario': roundedVenta,
        'referencia_tipo': 'LOTE',
        'referencia_id': newLoteId,
        'fecha_movimiento': now.toIso8601String(),
        'observaciones': _nullIfBlank(observaciones),
        ...AuditFields.createMap(actorUserId, now: now),
      });

      // 3. Recalcular stock_actual y actualizar precios vigentes en productos.
      final nuevoStock = await _calcularStockProducto(txn, productoId);
      await txn.update(
        DbTables.productos,
        {
          'precio_compra': roundedCompra,
          'precio_venta': roundedVenta,
          'stock_actual': nuevoStock,
          ...AuditFields.updateMap(actorUserId, now: now),
        },
        where: 'id = ?',
        whereArgs: [productoId],
      );

      return newLoteId;
    });

    final created = await getLoteById(loteId);
    if (created == null) {
      throw const InventarioException('No se pudo recuperar el lote creado.');
    }
    return created;
  }

  /// Registra una salida manual de un lote específico (merma, ajuste, consumo interno).
  Future<void> registrarSalidaManual({
    required int actorUserId,
    required int loteId,
    required double cantidad,
    required String motivo,
    String? observaciones,
  }) async {
    if (cantidad <= 0) {
      throw const InventarioException('La cantidad de salida debe ser mayor a 0.');
    }

    final db = await _db;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final rows = await txn.query(
        DbTables.lotes,
        where: 'id = ? AND ${AuditCols.activo} = 1',
        whereArgs: [loteId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventarioException('Lote no encontrado.');
      }

      final lote = rows.first;
      final disponible = (lote['cantidad_disponible'] as num).toDouble();
      if (cantidad > disponible) {
        throw InventarioException(
          'Stock insuficiente en el lote. Disponible: $disponible.',
        );
      }

      final productoId = lote['producto_id'] as int;
      final sucursalId = lote['sucursal_id'] as int;
      final precioCompra = (lote['precio_compra'] as num).toDouble();
      final precioVenta = (lote['precio_venta'] as num).toDouble();
      final nuevoSaldoLote = _roundQty(disponible - cantidad);

      await txn.update(
        DbTables.lotes,
        {
          'cantidad_disponible': nuevoSaldoLote,
          ...AuditFields.updateMap(actorUserId, now: now),
        },
        where: 'id = ?',
        whereArgs: [loteId],
      );

      await txn.insert(DbTables.movimientos, {
        'producto_id': productoId,
        'lote_id': loteId,
        'sucursal_id': sucursalId,
        'tipo_movimiento': TiposMovimiento.salida,
        'motivo': motivo,
        'cantidad': cantidad,
        'stock_anterior_lote': disponible,
        'stock_posterior_lote': nuevoSaldoLote,
        'precio_compra_unitario': precioCompra,
        'precio_venta_unitario': precioVenta,
        'referencia_tipo': 'MANUAL',
        'referencia_id': null,
        'fecha_movimiento': now.toIso8601String(),
        'observaciones': _nullIfBlank(observaciones),
        ...AuditFields.createMap(actorUserId, now: now),
      });

      final nuevoStock = await _calcularStockProducto(txn, productoId);
      await txn.update(
        DbTables.productos,
        {
          'stock_actual': nuevoStock,
          ...AuditFields.updateMap(actorUserId, now: now),
        },
        where: 'id = ?',
        whereArgs: [productoId],
      );
    });
  }

  /// Motor transaccional **FEFO** (*First Expired, First Out*) para consumir stock
  /// durante una venta (Módulo 04).
  ///
  /// Orden de consumo:
  /// 1. Lotes con `fecha_vencimiento` más próxima primero.
  /// 2. Lotes sin fecha de vencimiento (`NULL`) al final, por `fecha_compra` más antigua.
  ///
  /// Inserta automáticamente cada `movimientos` de tipo `SALIDA` (`VENTA`) y
  /// recalcula `productos.stock_actual`. Lanza [InventarioException] si el stock
  /// total es insuficiente (nunca permite stock negativo).
  Future<List<ConsumoLoteFefo>> consumirStockFefoEnTransaccion(
    Transaction txn, {
    required int actorUserId,
    required int productoId,
    required int sucursalId,
    required double cantidadRequerida,
    required double precioVentaUnitario,
    required int ventaId,
    String? observaciones,
    DateTime? now,
  }) async {
    if (cantidadRequerida <= 0) {
      throw const InventarioException('La cantidad a descontar debe ser mayor a 0.');
    }

    final timestamp = now ?? DateTime.now();
    final lotesRows = await txn.query(
      DbTables.lotes,
      where:
          'producto_id = ? AND ${AuditCols.activo} = 1 AND cantidad_disponible > 0',
      whereArgs: [productoId],
      orderBy:
          'CASE WHEN fecha_vencimiento IS NULL THEN 1 ELSE 0 END ASC, '
          'fecha_vencimiento ASC, fecha_compra ASC, id ASC',
    );

    var pendiente = cantidadRequerida;
    final consumos = <ConsumoLoteFefo>[];

    for (final row in lotesRows) {
      if (pendiente <= 0) break;

      final loteId = row['id'] as int;
      final codigoLote = row['codigo_lote'] as String;
      final disponible = (row['cantidad_disponible'] as num).toDouble();
      final precioCompra = (row['precio_compra'] as num).toDouble();

      final tomar = pendiente <= disponible ? pendiente : disponible;
      final saldoPosterior = _roundQty(disponible - tomar);

      await txn.update(
        DbTables.lotes,
        {
          'cantidad_disponible': saldoPosterior,
          ...AuditFields.updateMap(actorUserId, now: timestamp),
        },
        where: 'id = ?',
        whereArgs: [loteId],
      );

      await txn.insert(DbTables.movimientos, {
        'producto_id': productoId,
        'lote_id': loteId,
        'sucursal_id': sucursalId,
        'tipo_movimiento': TiposMovimiento.salida,
        'motivo': MotivosMovimiento.venta,
        'cantidad': tomar,
        'stock_anterior_lote': disponible,
        'stock_posterior_lote': saldoPosterior,
        'precio_compra_unitario': precioCompra,
        'precio_venta_unitario': MoonveFormatters.roundMoney(precioVentaUnitario),
        'referencia_tipo': 'VENTA',
        'referencia_id': ventaId,
        'fecha_movimiento': timestamp.toIso8601String(),
        'observaciones': _nullIfBlank(observaciones),
        ...AuditFields.createMap(actorUserId, now: timestamp),
      });

      consumos.add(
        ConsumoLoteFefo(
          loteId: loteId,
          codigoLote: codigoLote,
          cantidadConsumida: tomar,
          precioCompraUnitario: precioCompra,
        ),
      );
      pendiente = _roundQty(pendiente - tomar);
    }

    if (pendiente > 0.0001) {
      throw InventarioException(
        'Stock insuficiente para completar la operación (faltan $pendiente unidades).',
      );
    }

    final nuevoStock = await _calcularStockProducto(txn, productoId);
    await txn.update(
      DbTables.productos,
      {
        'stock_actual': nuevoStock,
        ...AuditFields.updateMap(actorUserId, now: timestamp),
      },
      where: 'id = ?',
      whereArgs: [productoId],
    );

    return consumos;
  }

  /// Obtiene un lote por ID con datos del producto.
  Future<LoteModel?> getLoteById(int id) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '$_lotesSelect WHERE l.id = ? AND l.${AuditCols.activo} = 1 LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return null;
    return LoteModel.fromMap(rows.first);
  }

  /// Lista lotes activos en orden FEFO con filtros opcionales.
  Future<List<LoteModel>> listLotes({
    String? query,
    int? productoId,
    bool soloConStock = true,
    bool soloPorVencerOVencidos = false,
    int diasAlerta = 30,
  }) async {
    final db = await _db;
    final whereParts = <String>[
      'l.${AuditCols.activo} = 1',
      'p.${AuditCols.activo} = 1',
    ];
    final args = <Object?>[];

    if (soloConStock) {
      whereParts.add('l.cantidad_disponible > 0');
    }
    if (productoId != null) {
      whereParts.add('l.producto_id = ?');
      args.add(productoId);
    }

    final trimmed = query?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      whereParts.add(
        '(LOWER(p.nombre) LIKE ? OR '
        'LOWER(l.codigo_lote) LIKE ? OR '
        "LOWER(COALESCE(p.codigo_barras, '')) LIKE ? OR "
        "LOWER(COALESCE(mp.nombre_marca, '')) LIKE ?)",
      );
      args.addAll([like, like, like, like]);
    }

    final sql =
        '$_lotesSelect WHERE ${whereParts.join(' AND ')} '
        'ORDER BY CASE WHEN l.fecha_vencimiento IS NULL THEN 1 ELSE 0 END ASC, '
        'l.fecha_vencimiento ASC, l.fecha_compra DESC, l.id DESC';

    final rows = await db.rawQuery(sql, args);
    final lotes = rows.map(LoteModel.fromMap).toList();

    if (!soloPorVencerOVencidos) return lotes;

    return lotes.where((lote) {
      final estado = lote.estadoVencimiento(diasAlerta: diasAlerta);
      return estado == EstadoVencimientoLote.vencido ||
          estado == EstadoVencimientoLote.porVencer;
    }).toList();
  }

  /// Lista el historial de movimientos (kardex) del más reciente al más antiguo.
  Future<List<MovimientoModel>> listMovimientos({
    String? query,
    String? tipoMovimiento,
    int? productoId,
    int limit = 200,
  }) async {
    final db = await _db;
    final whereParts = <String>['m.${AuditCols.activo} = 1'];
    final args = <Object?>[];

    if (tipoMovimiento != null && tipoMovimiento.isNotEmpty) {
      whereParts.add('m.tipo_movimiento = ?');
      args.add(tipoMovimiento);
    }
    if (productoId != null) {
      whereParts.add('m.producto_id = ?');
      args.add(productoId);
    }

    final trimmed = query?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      whereParts.add(
        '(LOWER(p.nombre) LIKE ? OR '
        'LOWER(l.codigo_lote) LIKE ? OR '
        'LOWER(m.motivo) LIKE ? OR '
        "LOWER(COALESCE(m.observaciones, '')) LIKE ?)",
      );
      args.addAll([like, like, like, like]);
    }

    final sql =
        '$_movimientosSelect WHERE ${whereParts.join(' AND ')} '
        'ORDER BY m.fecha_movimiento DESC, m.id DESC LIMIT ?';
    args.add(limit);

    final rows = await db.rawQuery(sql, args);
    return rows.map(MovimientoModel.fromMap).toList();
  }

  /// Obtiene días de alerta configurados en `configuracion_app`.
  Future<int> getDiasAlertaVencimiento() async {
    final db = await _db;
    final rows = await db.query(
      DbTables.configuracionApp,
      columns: ['dias_alerta_vencimiento'],
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) return 30;
    return (rows.first['dias_alerta_vencimiento'] as int?) ?? 30;
  }

  Future<int> _getSucursalActivaId(DatabaseExecutor db) async {
    final rows = await db.query(
      DbTables.configuracionApp,
      columns: ['sucursal_activa_id'],
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) return 1;
    return (rows.first['sucursal_activa_id'] as int?) ?? 1;
  }

  Future<double> _calcularStockProducto(
    DatabaseExecutor db,
    int productoId,
  ) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(cantidad_disponible), 0) AS total '
      'FROM ${DbTables.lotes} '
      'WHERE producto_id = ? AND ${AuditCols.activo} = 1 AND cantidad_disponible > 0',
      [productoId],
    );
    return _roundQty((rows.first['total'] as num?)?.toDouble() ?? 0);
  }

  double _roundQty(double value) => (value * 1000).roundToDouble() / 1000;

  String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
