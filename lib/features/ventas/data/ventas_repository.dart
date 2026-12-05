import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/models/audit_fields.dart';
import '../../../core/utils/formatters.dart';
import '../../cajas/data/cajas_repository.dart';
import '../../cajas/domain/caja_models.dart';
import '../../inventario/data/inventario_repository.dart';
import '../../inventario/domain/inventario_models.dart';
import '../domain/venta_models.dart';

/// Excepción controlada para reglas de negocio del módulo de Ventas.
class VentasException implements Exception {
  const VentasException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repositorio transaccional SQLite del Módulo 04 — Ventas de Productos.
///
/// Orquesta en una sola transacción atómica:
/// 1. Validación de caja abierta (`RN-501`).
/// 2. Generación de correlativo automático `numero_recibo` (`RN-601`).
/// 3. Cálculo de subtotal, descuento global fijo en Bs y total (`ADR-007`).
/// 4. Descuento de lotes en orden **FEFO** (`RN-402`), inserción de `detalle_ventas`
///    (congelando precio de venta y costo real del lote) y `movimientos` (`SALIDA`).
/// 5. Registro de pagos simples o **pago mixto** en el libro unificado
///    `movimientos_caja` (con `venta_id` y `descripcion`) + recálculo de `cajas`.
class VentasRepository {
  VentasRepository({
    DatabaseHelper? dbHelper,
    InventarioRepository? inventarioRepo,
    CajasRepository? cajasRepo,
  }) : _dbHelper = dbHelper ?? DatabaseHelper.instance,
       _inventarioRepo =
           inventarioRepo ??
           InventarioRepository(dbHelper: dbHelper ?? DatabaseHelper.instance),
       _cajasRepo =
           cajasRepo ??
           CajasRepository(dbHelper: dbHelper ?? DatabaseHelper.instance);

  final DatabaseHelper _dbHelper;
  final InventarioRepository _inventarioRepo;
  final CajasRepository _cajasRepo;

  Future<Database> get _db => _dbHelper.database;

  static const String _ventaSelect = '''
    SELECT
      v.*,
      TRIM(COALESCE(cl.nombres, '') || ' ' || COALESCE(cl.apellido_paterno, '') || ' ' || COALESCE(cl.apellido_materno, '')) AS cliente_nombre,
      s.nombre AS sucursal_nombre,
      u.nombre_usuario AS usuario_nombre
    FROM ${DbTables.ventas} v
    LEFT JOIN ${DbTables.clientes} cl ON cl.id = v.cliente_id
    LEFT JOIN ${DbTables.sucursales} s ON s.id = v.sucursal_id
    LEFT JOIN ${DbTables.usuarios} u ON u.id = v.usuario_creador_id
  ''';

  /// Registra una venta completa de forma atómica.
  Future<VentaCompletaModel> registrarVenta({
    required int actorUserId,
    required List<VentaItemInput> items,
    int clienteId = 1,
    double descuentoGlobal = 0,
    double montoEfectivo = 0,
    double montoQr = 0,
    double montoTransferencia = 0,
    double? montoRecibidoEfectivo,
    String? observaciones,
  }) async {
    if (items.isEmpty) {
      throw const VentasException('Agrega al menos un producto para vender.');
    }
    if (descuentoGlobal < 0) {
      throw const VentasException('El descuento global no puede ser negativo.');
    }
    if (montoEfectivo < 0 || montoQr < 0 || montoTransferencia < 0) {
      throw const VentasException('Los montos de pago no pueden ser negativos.');
    }

    // Consolidar ítems repetidos del mismo producto.
    final consolidated = <int, double>{};
    for (final item in items) {
      if (item.cantidad <= 0) {
        throw const VentasException('Todas las cantidades deben ser mayores a 0.');
      }
      consolidated[item.productoId] =
          (consolidated[item.productoId] ?? 0) + item.cantidad;
    }

    final db = await _db;
    final now = DateTime.now();

    final ventaId = await db.transaction<int>((txn) async {
      // 1. Obtener configuración y sucursal activa.
      final cfgRows = await txn.query(
        DbTables.configuracionApp,
        where: 'id = 1',
        limit: 1,
      );
      if (cfgRows.isEmpty) {
        throw const VentasException('Configuración de la app no encontrada.');
      }
      final cfg = cfgRows.first;
      final sucursalId = cfg['sucursal_activa_id'] as int;
      final prefijoRecibo = cfg['prefijo_recibo'] as String;
      final ultimoNumero = (cfg['ultimo_numero_recibo'] as int?) ?? 0;

      // 2. Validar que exista caja abierta en la sucursal activa.
      final cajaRows = await txn.query(
        DbTables.cajas,
        columns: ['id'],
        where:
            'sucursal_id = ? AND estado = ? AND ${AuditCols.activo} = 1',
        whereArgs: [sucursalId, EstadosCaja.abierta],
        orderBy: 'id DESC',
        limit: 1,
      );
      if (cajaRows.isEmpty) {
        throw const VentasException(
          'Debes abrir una caja antes de registrar una venta.',
        );
      }
      final cajaId = cajaRows.first['id'] as int;

      // 3. Cargar precios vigentes y validar productos activos.
      final preciosVentaPorProducto = <int, double>{};
      var subtotal = 0.0;

      for (final entry in consolidated.entries) {
        final prodRows = await txn.query(
          DbTables.productos,
          columns: ['id', 'nombre', 'precio_venta', 'stock_actual'],
          where: 'id = ? AND ${AuditCols.activo} = 1',
          whereArgs: [entry.key],
          limit: 1,
        );
        if (prodRows.isEmpty) {
          throw const VentasException('Uno de los productos ya no existe.');
        }
        final prod = prodRows.first;
        final precioVenta = (prod['precio_venta'] as num).toDouble();
        preciosVentaPorProducto[entry.key] = precioVenta;
        subtotal += precioVenta * entry.value;
      }

      subtotal = MoonveFormatters.roundMoney(subtotal);
      final desc = MoonveFormatters.roundMoney(descuentoGlobal);
      if (desc > subtotal) {
        throw VentasException(
          'El descuento (${MoonveFormatters.money(desc)}) no puede superar el subtotal (${MoonveFormatters.money(subtotal)}).',
        );
      }
      final total = MoonveFormatters.roundMoney(subtotal - desc);

      // 4. Validar cobertura de pago (simple o mixto).
      final efec = MoonveFormatters.roundMoney(montoEfectivo);
      final qr = MoonveFormatters.roundMoney(montoQr);
      final transf = MoonveFormatters.roundMoney(montoTransferencia);
      final sumaPagos = MoonveFormatters.roundMoney(efec + qr + transf);

      if ((sumaPagos - total).abs() > 0.005) {
        throw VentasException(
          'La suma de pagos (${MoonveFormatters.money(sumaPagos)}) debe ser igual al total (${MoonveFormatters.money(total)}).',
        );
      }

      double? recibido;
      var cambio = 0.0;
      if (efec > 0 && montoRecibidoEfectivo != null) {
        recibido = MoonveFormatters.roundMoney(montoRecibidoEfectivo);
        if (recibido < efec) {
          throw const VentasException(
            'El monto recibido en efectivo es menor al importe en efectivo a cobrar.',
          );
        }
        cambio = MoonveFormatters.roundMoney(recibido - efec);
      }

      final metodoPago = _resolveMetodoPago(
        efectivo: efec,
        qr: qr,
        transferencia: transf,
      );

      // 5. Generar correlativo automático de recibo.
      final nuevoNumero = ultimoNumero + 1;
      final numeroRecibo =
          '$prefijoRecibo${nuevoNumero.toString().padLeft(6, '0')}';

      await txn.update(
        DbTables.configuracionApp,
        {
          'ultimo_numero_recibo': nuevoNumero,
          ...AuditFields.updateMap(actorUserId, now: now),
        },
        where: 'id = 1',
      );

      // 6. Insertar cabecera de venta.
      final newVentaId = await txn.insert(DbTables.ventas, {
        'numero_recibo': numeroRecibo,
        'caja_id': cajaId,
        'sucursal_id': sucursalId,
        'cliente_id': clienteId,
        'fecha_venta': now.toIso8601String(),
        'subtotal': subtotal,
        'descuento_global': desc,
        'total': total,
        'metodo_pago': metodoPago,
        'monto_efectivo': efec,
        'monto_qr': qr,
        'monto_transferencia': transf,
        'monto_recibido': recibido,
        'cambio_vuelto': cambio,
        'estado': EstadosVenta.completada,
        'motivo_anulacion': null,
        'observaciones': _nullIfBlank(observaciones),
        ...AuditFields.createMap(actorUserId, now: now),
      });

      // 7. Consumir lotes en orden FEFO e insertar líneas de detalle_ventas.
      for (final entry in consolidated.entries) {
        final productoId = entry.key;
        final cantidad = entry.value;
        final precioVenta = preciosVentaPorProducto[productoId]!;

        final consumos = await _inventarioRepo.consumirStockFefoEnTransaccion(
          txn,
          actorUserId: actorUserId,
          productoId: productoId,
          sucursalId: sucursalId,
          cantidadRequerida: cantidad,
          precioVentaUnitario: precioVenta,
          ventaId: newVentaId,
          observaciones: 'Venta $numeroRecibo',
          now: now,
        );

        for (final tramo in consumos) {
          final totalLinea = MoonveFormatters.roundMoney(
            precioVenta * tramo.cantidadConsumida,
          );
          await txn.insert(DbTables.detalleVentas, {
            'venta_id': newVentaId,
            'producto_id': productoId,
            'lote_id': tramo.loteId,
            'precio_compra_unitario': tramo.precioCompraUnitario,
            'precio_venta_unitario': precioVenta,
            'cantidad': tramo.cantidadConsumida,
            'total': totalLinea,
            ...AuditFields.createMap(actorUserId, now: now),
          });
        }
      }

      // 8. Registrar cada método de pago usado en el libro unificado `movimientos_caja`.
      final sufijoMixto = metodoPago == MetodosPago.mixto ? ' - Pago mixto' : '';
      if (efec > 0) {
        await _cajasRepo.registrarMovimientoCajaEnTransaccion(
          txn,
          actorUserId: actorUserId,
          cajaId: cajaId,
          ventaId: newVentaId,
          tipo: TiposMovimientoCaja.ingreso,
          origen: OrigenesMovimientoCaja.venta,
          metodoPago: MetodosPago.efectivo,
          monto: efec,
          descripcion: 'Cobro venta $numeroRecibo (Efectivo$sufijoMixto)',
          now: now,
        );
      }
      if (qr > 0) {
        await _cajasRepo.registrarMovimientoCajaEnTransaccion(
          txn,
          actorUserId: actorUserId,
          cajaId: cajaId,
          ventaId: newVentaId,
          tipo: TiposMovimientoCaja.ingreso,
          origen: OrigenesMovimientoCaja.venta,
          metodoPago: MetodosPago.qr,
          monto: qr,
          descripcion: 'Cobro venta $numeroRecibo (QR$sufijoMixto)',
          now: now,
        );
      }
      if (transf > 0) {
        await _cajasRepo.registrarMovimientoCajaEnTransaccion(
          txn,
          actorUserId: actorUserId,
          cajaId: cajaId,
          ventaId: newVentaId,
          tipo: TiposMovimientoCaja.ingreso,
          origen: OrigenesMovimientoCaja.venta,
          metodoPago: MetodosPago.transferencia,
          monto: transf,
          descripcion: 'Cobro venta $numeroRecibo (Transferencia$sufijoMixto)',
          now: now,
        );
      }

      // 9. Recalcular acumulados de la caja activa desde `movimientos_caja`.
      await _cajasRepo.recalcularTotalesCajaEnTransaccion(
        txn,
        cajaId: cajaId,
        actorUserId: actorUserId,
        now: now,
      );

      return newVentaId;
    });

    final completa = await getVentaCompleta(ventaId);
    if (completa == null) {
      throw const VentasException('No se pudo recuperar la venta registrada.');
    }
    return completa;
  }

  /// Anula una venta completada devolviendo stock a los lotes originales y
  /// registrando el egreso de reversión en `movimientos_caja`.
  Future<VentaCompletaModel> anularVenta({
    required int actorUserId,
    required int ventaId,
    required String motivo,
  }) async {
    final cleanMotivo = motivo.trim();
    if (cleanMotivo.isEmpty) {
      throw const VentasException('Debes indicar el motivo de anulación.');
    }

    final db = await _db;
    final now = DateTime.now();

    await db.transaction((txn) async {
      final ventaRows = await txn.query(
        DbTables.ventas,
        where: 'id = ? AND ${AuditCols.activo} = 1',
        whereArgs: [ventaId],
        limit: 1,
      );
      if (ventaRows.isEmpty) {
        throw const VentasException('Venta no encontrada.');
      }
      final venta = ventaRows.first;
      if (venta['estado'] != EstadosVenta.completada) {
        throw const VentasException('Esta venta ya se encuentra anulada.');
      }

      final numeroRecibo = venta['numero_recibo'] as String;
      final sucursalId = venta['sucursal_id'] as int;
      final originalCajaId = venta['caja_id'] as int;

      // Determinar caja abierta donde registrar el egreso de anulación.
      int? targetCajaId;
      final origCajaRows = await txn.query(
        DbTables.cajas,
        columns: ['id', 'estado'],
        where: 'id = ?',
        whereArgs: [originalCajaId],
        limit: 1,
      );
      if (origCajaRows.isNotEmpty &&
          origCajaRows.first['estado'] == EstadosCaja.abierta) {
        targetCajaId = originalCajaId;
      } else {
        final activeCajaRows = await txn.query(
          DbTables.cajas,
          columns: ['id'],
          where:
              'sucursal_id = ? AND estado = ? AND ${AuditCols.activo} = 1',
          whereArgs: [sucursalId, EstadosCaja.abierta],
          orderBy: 'id DESC',
          limit: 1,
        );
        if (activeCajaRows.isEmpty) {
          throw const VentasException(
            'La caja original ya cerró. Abre una caja activa para registrar la devolución de dinero de esta anulación.',
          );
        }
        targetCajaId = activeCajaRows.first['id'] as int;
      }

      // 1. Marcar venta como ANULADA.
      await txn.update(
        DbTables.ventas,
        {
          'estado': EstadosVenta.anulada,
          'motivo_anulacion': cleanMotivo,
          ...AuditFields.updateMap(actorUserId, now: now),
        },
        where: 'id = ?',
        whereArgs: [ventaId],
      );

      // 2. Devolver stock a cada lote original y registrar movimiento INGRESO.
      final detalles = await txn.query(
        DbTables.detalleVentas,
        where: 'venta_id = ? AND ${AuditCols.activo} = 1',
        whereArgs: [ventaId],
      );

      final productosAfectados = <int>{};
      for (final det in detalles) {
        final productoId = det['producto_id'] as int;
        final loteId = det['lote_id'] as int;
        final cantidad = (det['cantidad'] as num).toDouble();
        final precioCompra = (det['precio_compra_unitario'] as num).toDouble();
        final precioVenta = (det['precio_venta_unitario'] as num).toDouble();
        productosAfectados.add(productoId);

        final loteRows = await txn.query(
          DbTables.lotes,
          columns: ['cantidad_disponible'],
          where: 'id = ?',
          whereArgs: [loteId],
          limit: 1,
        );
        final anterior = (loteRows.first['cantidad_disponible'] as num).toDouble();
        final posterior = ((anterior + cantidad) * 1000).roundToDouble() / 1000;

        await txn.update(
          DbTables.lotes,
          {
            'cantidad_disponible': posterior,
            ...AuditFields.updateMap(actorUserId, now: now),
          },
          where: 'id = ?',
          whereArgs: [loteId],
        );

        await txn.insert(DbTables.movimientos, {
          'producto_id': productoId,
          'lote_id': loteId,
          'sucursal_id': sucursalId,
          'tipo_movimiento': TiposMovimiento.ingreso,
          'motivo': MotivosMovimiento.anulacionVenta,
          'cantidad': cantidad,
          'stock_anterior_lote': anterior,
          'stock_posterior_lote': posterior,
          'precio_compra_unitario': precioCompra,
          'precio_venta_unitario': precioVenta,
          'referencia_tipo': 'VENTA',
          'referencia_id': ventaId,
          'fecha_movimiento': now.toIso8601String(),
          'observaciones': 'Anulación $numeroRecibo: $cleanMotivo',
          ...AuditFields.createMap(actorUserId, now: now),
        });
      }

      for (final prodId in productosAfectados) {
        final stockRows = await txn.rawQuery(
          'SELECT COALESCE(SUM(cantidad_disponible), 0) AS total '
          'FROM ${DbTables.lotes} '
          'WHERE producto_id = ? AND ${AuditCols.activo} = 1 AND cantidad_disponible > 0',
          [prodId],
        );
        final nuevoStock = (stockRows.first['total'] as num).toDouble();
        await txn.update(
          DbTables.productos,
          {
            'stock_actual': nuevoStock,
            ...AuditFields.updateMap(actorUserId, now: now),
          },
          where: 'id = ?',
          whereArgs: [prodId],
        );
      }

      // 3. Registrar egresos de reversión en `movimientos_caja` por cada método cobrado.
      final efec = (venta['monto_efectivo'] as num).toDouble();
      final qr = (venta['monto_qr'] as num).toDouble();
      final transf = (venta['monto_transferencia'] as num).toDouble();

      if (efec > 0) {
        await _cajasRepo.registrarMovimientoCajaEnTransaccion(
          txn,
          actorUserId: actorUserId,
          cajaId: targetCajaId,
          ventaId: ventaId,
          tipo: TiposMovimientoCaja.egreso,
          origen: OrigenesMovimientoCaja.anulacionVenta,
          metodoPago: MetodosPago.efectivo,
          monto: efec,
          descripcion: 'Anulación venta $numeroRecibo (Efectivo): $cleanMotivo',
          now: now,
        );
      }
      if (qr > 0) {
        await _cajasRepo.registrarMovimientoCajaEnTransaccion(
          txn,
          actorUserId: actorUserId,
          cajaId: targetCajaId,
          ventaId: ventaId,
          tipo: TiposMovimientoCaja.egreso,
          origen: OrigenesMovimientoCaja.anulacionVenta,
          metodoPago: MetodosPago.qr,
          monto: qr,
          descripcion: 'Anulación venta $numeroRecibo (QR): $cleanMotivo',
          now: now,
        );
      }
      if (transf > 0) {
        await _cajasRepo.registrarMovimientoCajaEnTransaccion(
          txn,
          actorUserId: actorUserId,
          cajaId: targetCajaId,
          ventaId: ventaId,
          tipo: TiposMovimientoCaja.egreso,
          origen: OrigenesMovimientoCaja.anulacionVenta,
          metodoPago: MetodosPago.transferencia,
          monto: transf,
          descripcion:
              'Anulación venta $numeroRecibo (Transferencia): $cleanMotivo',
          now: now,
        );
      }

      await _cajasRepo.recalcularTotalesCajaEnTransaccion(
        txn,
        cajaId: targetCajaId,
        actorUserId: actorUserId,
        now: now,
      );
    });

    final updated = await getVentaCompleta(ventaId);
    if (updated == null) {
      throw const VentasException('Venta no encontrada.');
    }
    return updated;
  }

  /// Lista ventas con búsqueda por recibo o cliente y filtro opcional de estado.
  Future<List<VentaModel>> listVentas({
    String? query,
    String? estado,
    int? cajaId,
    int limit = 150,
  }) async {
    final db = await _db;
    final whereParts = <String>['v.${AuditCols.activo} = 1'];
    final args = <Object?>[];

    if (estado != null && estado.isNotEmpty) {
      whereParts.add('v.estado = ?');
      args.add(estado);
    }
    if (cajaId != null) {
      whereParts.add('v.caja_id = ?');
      args.add(cajaId);
    }

    final trimmed = query?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      whereParts.add(
        '(LOWER(v.numero_recibo) LIKE ? OR '
        "LOWER(COALESCE(cl.nombres, '')) LIKE ? OR "
        "LOWER(COALESCE(cl.apellido_paterno, '')) LIKE ? OR "
        "LOWER(COALESCE(cl.cedula_o_nit, '')) LIKE ?)",
      );
      args.addAll([like, like, like, like]);
    }

    args.add(limit);
    final rows = await db.rawQuery(
      '$_ventaSelect WHERE ${whereParts.join(' AND ')} '
      'ORDER BY v.fecha_venta DESC, v.id DESC LIMIT ?',
      args,
    );
    return rows.map(VentaModel.fromMap).toList();
  }

  /// Obtiene la venta completa: cabecera, líneas de detalle y registros en `movimientos_caja`.
  Future<VentaCompletaModel?> getVentaCompleta(int ventaId) async {
    final db = await _db;
    final ventaRows = await db.rawQuery(
      '$_ventaSelect WHERE v.id = ? AND v.${AuditCols.activo} = 1 LIMIT 1',
      [ventaId],
    );
    if (ventaRows.isEmpty) return null;

    final detalleRows = await db.rawQuery(
      '''
      SELECT
        dv.*,
        p.nombre AS producto_nombre,
        l.codigo_lote AS codigo_lote
      FROM ${DbTables.detalleVentas} dv
      INNER JOIN ${DbTables.productos} p ON p.id = dv.producto_id
      INNER JOIN ${DbTables.lotes} l ON l.id = dv.lote_id
      WHERE dv.venta_id = ? AND dv.${AuditCols.activo} = 1
      ORDER BY dv.id ASC
      ''',
      [ventaId],
    );

    final pagosRows = await db.rawQuery(
      '''
      SELECT
        mc.*,
        v.numero_recibo AS numero_recibo,
        u.nombre_usuario AS usuario_nombre
      FROM ${DbTables.movimientosCaja} mc
      LEFT JOIN ${DbTables.ventas} v ON v.id = mc.venta_id
      LEFT JOIN ${DbTables.usuarios} u ON u.id = mc.usuario_creador_id
      WHERE mc.venta_id = ? AND mc.${AuditCols.activo} = 1
      ORDER BY mc.id ASC
      ''',
      [ventaId],
    );

    return VentaCompletaModel(
      venta: VentaModel.fromMap(ventaRows.first),
      detalles: detalleRows.map(DetalleVentaModel.fromMap).toList(),
      pagosCaja: pagosRows.map(MovimientoCajaModel.fromMap).toList(),
    );
  }

  String _resolveMetodoPago({
    required double efectivo,
    required double qr,
    required double transferencia,
  }) {
    final usados = <String>[
      if (efectivo > 0) MetodosPago.efectivo,
      if (qr > 0) MetodosPago.qr,
      if (transferencia > 0) MetodosPago.transferencia,
    ];
    if (usados.length > 1) return MetodosPago.mixto;
    if (usados.length == 1) return usados.first;
    return MetodosPago.efectivo;
  }

  String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
