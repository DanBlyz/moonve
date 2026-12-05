import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/models/audit_fields.dart';
import '../../../core/utils/formatters.dart';
import '../domain/caja_models.dart';

/// Excepción controlada para reglas de negocio en Control de Cajas.
class CajasException implements Exception {
  const CajasException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repositorio SQLite del Módulo 02 — Control de Cajas y `movimientos_caja`.
///
/// Centraliza apertura, libro financiero unificado (`movimientos_caja` con
/// relación a `ventas` y `descripcion`), recálculo atómico de totales por
/// método de pago (`Efectivo`, `QR`, `Transferencia`) y cierre con arqueo.
class CajasRepository {
  CajasRepository({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  static const String _cajaSelect = '''
    SELECT
      c.*,
      s.nombre AS sucursal_nombre,
      ua.nombre_usuario AS usuario_apertura_nombre,
      uc.nombre_usuario AS usuario_cierre_nombre
    FROM ${DbTables.cajas} c
    LEFT JOIN ${DbTables.sucursales} s ON s.id = c.sucursal_id
    LEFT JOIN ${DbTables.usuarios} ua ON ua.id = c.usuario_apertura_id
    LEFT JOIN ${DbTables.usuarios} uc ON uc.id = c.usuario_cierre_id
  ''';

  static const String _movCajaSelect = '''
    SELECT
      mc.*,
      v.numero_recibo AS numero_recibo,
      u.nombre_usuario AS usuario_nombre
    FROM ${DbTables.movimientosCaja} mc
    LEFT JOIN ${DbTables.ventas} v ON v.id = mc.venta_id
    LEFT JOIN ${DbTables.usuarios} u ON u.id = mc.usuario_creador_id
  ''';

  /// Devuelve la caja abierta actual de la sucursal activa (o `null` si está cerrada).
  Future<CajaModel?> getCajaAbierta({int? sucursalId}) async {
    final db = await _db;
    final resolvedSucursal = sucursalId ?? await _getSucursalActivaId(db);
    final rows = await db.rawQuery(
      '$_cajaSelect '
      'WHERE c.sucursal_id = ? AND c.estado = ? AND c.${AuditCols.activo} = 1 '
      'ORDER BY c.id DESC LIMIT 1',
      [resolvedSucursal, EstadosCaja.abierta],
    );
    if (rows.isEmpty) return null;
    return CajaModel.fromMap(rows.first);
  }

  /// Obtiene una caja específica por ID.
  Future<CajaModel?> getCajaById(int cajaId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '$_cajaSelect WHERE c.id = ? AND c.${AuditCols.activo} = 1 LIMIT 1',
      [cajaId],
    );
    if (rows.isEmpty) return null;
    return CajaModel.fromMap(rows.first);
  }

  /// Abre una nueva caja con monto inicial en efectivo (Bs).
  /// Regla RN-501: solo puede existir 1 caja abierta por sucursal.
  Future<CajaModel> abrirCaja({
    required int actorUserId,
    required double montoAperturaEfectivo,
    int? sucursalId,
    String? observaciones,
  }) async {
    if (montoAperturaEfectivo < 0) {
      throw const CajasException(
        'El monto inicial en efectivo no puede ser negativo.',
      );
    }

    final db = await _db;
    final resolvedSucursal = sucursalId ?? await _getSucursalActivaId(db);
    final abierta = await getCajaAbierta(sucursalId: resolvedSucursal);
    if (abierta != null) {
      throw const CajasException(
        'Ya existe una caja abierta en esta sucursal. Debes cerrarla antes de abrir otra.',
      );
    }

    final monto = MoonveFormatters.roundMoney(montoAperturaEfectivo);
    final now = DateTime.now();

    final id = await db.insert(DbTables.cajas, {
      'sucursal_id': resolvedSucursal,
      'usuario_apertura_id': actorUserId,
      'fecha_apertura': now.toIso8601String(),
      'monto_apertura_efectivo': monto,
      'total_efectivo': 0,
      'total_qr': 0,
      'total_transferencia': 0,
      'total_ingresos_manuales': 0,
      'total_egresos_manuales': 0,
      'monto_cierre_efectivo_esperado': monto,
      'monto_cierre_total_esperado': monto,
      'estado': EstadosCaja.abierta,
      'observaciones': _nullIfBlank(observaciones),
      ...AuditFields.createMap(actorUserId, now: now),
    });

    final created = await getCajaById(id);
    if (created == null) {
      throw const CajasException('No se pudo recuperar la caja abierta.');
    }
    return created;
  }

  /// Registra un ingreso o egreso manual de dinero en la caja abierta y
  /// recalcula atómicamente los totales de la caja.
  Future<CajaModel> registrarMovimientoManual({
    required int actorUserId,
    required int cajaId,
    required String tipo,
    required String metodoPago,
    required double monto,
    required String descripcion,
  }) async {
    if (monto <= 0) {
      throw const CajasException('El monto debe ser mayor a 0.');
    }
    if (descripcion.trim().isEmpty) {
      throw const CajasException('La descripción del movimiento es obligatoria.');
    }
    if (!MetodosPago.individuales.contains(metodoPago)) {
      throw const CajasException('Método de pago no válido.');
    }

    final origen = tipo == TiposMovimientoCaja.ingreso
        ? OrigenesMovimientoCaja.ingresoManual
        : OrigenesMovimientoCaja.egresoManual;

    final db = await _db;
    final now = DateTime.now();

    await db.transaction((txn) async {
      await _assertCajaAbiertaEnTxn(txn, cajaId);
      await registrarMovimientoCajaEnTransaccion(
        txn,
        actorUserId: actorUserId,
        cajaId: cajaId,
        ventaId: null,
        tipo: tipo,
        origen: origen,
        metodoPago: metodoPago,
        monto: monto,
        descripcion: descripcion.trim(),
        now: now,
      );
      await recalcularTotalesCajaEnTransaccion(
        txn,
        cajaId: cajaId,
        actorUserId: actorUserId,
        now: now,
      );
    });

    final updated = await getCajaById(cajaId);
    if (updated == null) {
      throw const CajasException('Caja no encontrada.');
    }
    return updated;
  }

  /// Inserta una fila en `movimientos_caja` dentro de una transacción activa.
  ///
  /// Reutilizable por el Módulo 04 (Ventas) para registrar cada pago simple o
  /// tramo de pago mixto vinculado a `venta_id` (`ADR-007`).
  Future<int> registrarMovimientoCajaEnTransaccion(
    Transaction txn, {
    required int actorUserId,
    required int cajaId,
    int? ventaId,
    required String tipo,
    required String origen,
    required String metodoPago,
    required double monto,
    required String descripcion,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    return txn.insert(DbTables.movimientosCaja, {
      'caja_id': cajaId,
      'venta_id': ventaId,
      'tipo': tipo,
      'origen': origen,
      'metodo_pago': metodoPago,
      'monto': MoonveFormatters.roundMoney(monto),
      'descripcion': descripcion.trim(),
      'fecha_movimiento': timestamp.toIso8601String(),
      ...AuditFields.createMap(actorUserId, now: timestamp),
    });
  }

  /// Recalcula exactamente todos los acumulados de `cajas` desde el libro
  /// unificado `movimientos_caja` dentro de una transacción.
  Future<void> recalcularTotalesCajaEnTransaccion(
    Transaction txn, {
    required int cajaId,
    required int actorUserId,
    DateTime? now,
  }) async {
    final cajaRows = await txn.query(
      DbTables.cajas,
      columns: ['monto_apertura_efectivo'],
      where: 'id = ?',
      whereArgs: [cajaId],
      limit: 1,
    );
    if (cajaRows.isEmpty) {
      throw const CajasException('Caja no encontrada para recálculo.');
    }
    final apertura =
        (cajaRows.first['monto_apertura_efectivo'] as num).toDouble();

    final aggRows = await txn.rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE
          WHEN origen = '${OrigenesMovimientoCaja.venta}' AND metodo_pago = '${MetodosPago.efectivo}' THEN monto
          WHEN origen = '${OrigenesMovimientoCaja.anulacionVenta}' AND metodo_pago = '${MetodosPago.efectivo}' THEN -monto
          ELSE 0 END), 0) AS total_efectivo,
        COALESCE(SUM(CASE
          WHEN origen = '${OrigenesMovimientoCaja.venta}' AND metodo_pago = '${MetodosPago.qr}' THEN monto
          WHEN origen = '${OrigenesMovimientoCaja.anulacionVenta}' AND metodo_pago = '${MetodosPago.qr}' THEN -monto
          ELSE 0 END), 0) AS total_qr,
        COALESCE(SUM(CASE
          WHEN origen = '${OrigenesMovimientoCaja.venta}' AND metodo_pago = '${MetodosPago.transferencia}' THEN monto
          WHEN origen = '${OrigenesMovimientoCaja.anulacionVenta}' AND metodo_pago = '${MetodosPago.transferencia}' THEN -monto
          ELSE 0 END), 0) AS total_transferencia,
        COALESCE(SUM(CASE
          WHEN origen = '${OrigenesMovimientoCaja.ingresoManual}' THEN monto
          ELSE 0 END), 0) AS total_ingresos_manuales,
        COALESCE(SUM(CASE
          WHEN origen = '${OrigenesMovimientoCaja.egresoManual}' THEN monto
          ELSE 0 END), 0) AS total_egresos_manuales,
        COALESCE(SUM(CASE
          WHEN tipo = '${TiposMovimientoCaja.ingreso}' AND metodo_pago = '${MetodosPago.efectivo}' THEN monto
          WHEN tipo = '${TiposMovimientoCaja.egreso}' AND metodo_pago = '${MetodosPago.efectivo}' THEN -monto
          ELSE 0 END), 0) AS neto_efectivo,
        COALESCE(SUM(CASE
          WHEN tipo = '${TiposMovimientoCaja.ingreso}' THEN monto
          WHEN tipo = '${TiposMovimientoCaja.egreso}' THEN -monto
          ELSE 0 END), 0) AS neto_total
      FROM ${DbTables.movimientosCaja}
      WHERE caja_id = ? AND ${AuditCols.activo} = 1
      ''',
      [cajaId],
    );

    final agg = aggRows.first;
    final totalEfectivo = MoonveFormatters.roundMoney(
      (agg['total_efectivo'] as num).toDouble(),
    );
    final totalQr = MoonveFormatters.roundMoney(
      (agg['total_qr'] as num).toDouble(),
    );
    final totalTransferencia = MoonveFormatters.roundMoney(
      (agg['total_transferencia'] as num).toDouble(),
    );
    final totalIngresosManuales = MoonveFormatters.roundMoney(
      (agg['total_ingresos_manuales'] as num).toDouble(),
    );
    final totalEgresosManuales = MoonveFormatters.roundMoney(
      (agg['total_egresos_manuales'] as num).toDouble(),
    );
    final netoEfectivo = (agg['neto_efectivo'] as num).toDouble();
    final netoTotal = (agg['neto_total'] as num).toDouble();

    final efectivoEsperado = MoonveFormatters.roundMoney(
      apertura + netoEfectivo,
    );
    final cierreTotalEsperado = MoonveFormatters.roundMoney(
      apertura + netoTotal,
    );

    await txn.update(
      DbTables.cajas,
      {
        'total_efectivo': totalEfectivo,
        'total_qr': totalQr,
        'total_transferencia': totalTransferencia,
        'total_ingresos_manuales': totalIngresosManuales,
        'total_egresos_manuales': totalEgresosManuales,
        'monto_cierre_efectivo_esperado': efectivoEsperado,
        'monto_cierre_total_esperado': cierreTotalEsperado,
        ...AuditFields.updateMap(actorUserId, now: now),
      },
      where: 'id = ?',
      whereArgs: [cajaId],
    );
  }

  /// Cierra la caja abierta registrando el efectivo físico contado y calculando
  /// automáticamente la diferencia (sobrante o faltante).
  Future<CajaModel> cerrarCaja({
    required int actorUserId,
    required int cajaId,
    required double montoCierreRealEfectivo,
    String? observaciones,
  }) async {
    if (montoCierreRealEfectivo < 0) {
      throw const CajasException(
        'El monto real contado en efectivo no puede ser negativo.',
      );
    }

    final db = await _db;
    final now = DateTime.now();

    await db.transaction((txn) async {
      await _assertCajaAbiertaEnTxn(txn, cajaId);
      await recalcularTotalesCajaEnTransaccion(
        txn,
        cajaId: cajaId,
        actorUserId: actorUserId,
        now: now,
      );

      final rows = await txn.query(
        DbTables.cajas,
        columns: ['monto_cierre_efectivo_esperado', 'observaciones'],
        where: 'id = ?',
        whereArgs: [cajaId],
        limit: 1,
      );
      final esperadoEfectivo =
          (rows.first['monto_cierre_efectivo_esperado'] as num).toDouble();
      final obsPrevia = rows.first['observaciones'] as String?;

      final realEfectivo = MoonveFormatters.roundMoney(montoCierreRealEfectivo);
      final diferencia = MoonveFormatters.roundMoney(
        realEfectivo - esperadoEfectivo,
      );

      final obsFinal = _mergeObservaciones(obsPrevia, observaciones);

      await txn.update(
        DbTables.cajas,
        {
          'monto_cierre_real_efectivo': realEfectivo,
          'diferencia_efectivo': diferencia,
          'usuario_cierre_id': actorUserId,
          'fecha_cierre': now.toIso8601String(),
          'estado': EstadosCaja.cerrada,
          'observaciones': obsFinal,
          ...AuditFields.updateMap(actorUserId, now: now),
        },
        where: 'id = ?',
        whereArgs: [cajaId],
      );
    });

    final closed = await getCajaById(cajaId);
    if (closed == null) {
      throw const CajasException('No se pudo recuperar la caja cerrada.');
    }
    return closed;
  }

  /// Lista todos los movimientos financieros de una caja (filtrables por método y tipo).
  Future<List<MovimientoCajaModel>> listMovimientosCaja({
    required int cajaId,
    String? metodoPago,
    String? tipo,
  }) async {
    final db = await _db;
    final whereParts = <String>[
      'mc.caja_id = ?',
      'mc.${AuditCols.activo} = 1',
    ];
    final args = <Object?>[cajaId];

    if (metodoPago != null && metodoPago.isNotEmpty) {
      whereParts.add('mc.metodo_pago = ?');
      args.add(metodoPago);
    }
    if (tipo != null && tipo.isNotEmpty) {
      whereParts.add('mc.tipo = ?');
      args.add(tipo);
    }

    final rows = await db.rawQuery(
      '$_movCajaSelect WHERE ${whereParts.join(' AND ')} '
      'ORDER BY mc.fecha_movimiento DESC, mc.id DESC',
      args,
    );
    return rows.map(MovimientoCajaModel.fromMap).toList();
  }

  /// Lista el historial de cajas cerradas (más reciente primero).
  Future<List<CajaModel>> listHistorialCajas({
    int? sucursalId,
    int limit = 50,
  }) async {
    final db = await _db;
    final whereParts = <String>[
      'c.${AuditCols.activo} = 1',
      'c.estado = ?',
    ];
    final args = <Object?>[EstadosCaja.cerrada];

    if (sucursalId != null) {
      whereParts.add('c.sucursal_id = ?');
      args.add(sucursalId);
    }

    args.add(limit);
    final rows = await db.rawQuery(
      '$_cajaSelect WHERE ${whereParts.join(' AND ')} '
      'ORDER BY c.fecha_cierre DESC, c.id DESC LIMIT ?',
      args,
    );
    return rows.map(CajaModel.fromMap).toList();
  }

  Future<void> _assertCajaAbiertaEnTxn(Transaction txn, int cajaId) async {
    final rows = await txn.query(
      DbTables.cajas,
      columns: ['estado'],
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [cajaId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const CajasException('Caja no encontrada.');
    }
    if (rows.first['estado'] != EstadosCaja.abierta) {
      throw const CajasException('La caja ya se encuentra cerrada.');
    }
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

  String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  String? _mergeObservaciones(String? prev, String? next) {
    final a = _nullIfBlank(prev);
    final b = _nullIfBlank(next);
    if (a == null) return b;
    if (b == null) return a;
    return '$a | Cierre: $b';
  }
}
