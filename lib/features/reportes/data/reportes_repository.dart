import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/utils/formatters.dart';
import '../../cajas/domain/caja_models.dart';
import '../../inventario/data/inventario_repository.dart';
import '../../inventario/domain/inventario_models.dart';
import '../../productos/data/productos_repository.dart';
import '../../ventas/domain/venta_models.dart';
import '../domain/reportes_models.dart';

/// Repositorio analítico SQLite del Módulo 05 — Reportes.
class ReportesRepository {
  ReportesRepository({
    DatabaseHelper? dbHelper,
    InventarioRepository? inventarioRepo,
    ProductosRepository? productosRepo,
  }) : _dbHelper = dbHelper ?? DatabaseHelper.instance,
       _inventarioRepo =
           inventarioRepo ??
           InventarioRepository(dbHelper: dbHelper ?? DatabaseHelper.instance),
       _productosRepo =
           productosRepo ??
           ProductosRepository(dbHelper: dbHelper ?? DatabaseHelper.instance);

  final DatabaseHelper _dbHelper;
  final InventarioRepository _inventarioRepo;
  final ProductosRepository _productosRepo;

  Future<Database> get _db => _dbHelper.database;

  /// Obtiene metadatos de la sucursal activa para encabezados de reportes y PDF.
  Future<ReporteContexto> getContexto({
    required DateTime desde,
    required DateTime hasta,
    required String usuarioGenerador,
  }) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT s.nombre, s.direccion, s.telefono, s.nit
      FROM ${DbTables.configuracionApp} cfg
      INNER JOIN ${DbTables.sucursales} s ON s.id = cfg.sucursal_activa_id
      WHERE cfg.id = 1
      LIMIT 1
    ''');
    if (rows.isEmpty) {
      return ReporteContexto(
        sucursalNombre: 'Moonve',
        sucursalDireccion: '',
        desde: desde,
        hasta: hasta,
        usuarioGenerador: usuarioGenerador,
      );
    }
    final r = rows.first;
    return ReporteContexto(
      sucursalNombre: r['nombre'] as String,
      sucursalDireccion: r['direccion'] as String,
      sucursalTelefono: r['telefono'] as String?,
      sucursalNit: r['nit'] as String?,
      desde: desde,
      hasta: hasta,
      usuarioGenerador: usuarioGenerador,
    );
  }

  /// 1. Reporte de Utilidades reales en Bs (ventas `COMPLETADA` en rango de fechas).
  Future<ReporteUtilidadesData> getReporteUtilidades({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final db = await _db;
    final (startIso, endIso) = _dateRangeIso(desde, hasta);

    final ventaRows = await db.rawQuery(
      '''
      SELECT
        v.id,
        v.numero_recibo,
        v.fecha_venta,
        v.subtotal,
        v.descuento_global,
        v.total,
        v.metodo_pago,
        TRIM(COALESCE(cl.nombres, '') || ' ' || COALESCE(cl.apellido_paterno, '')) AS cliente_nombre,
        COALESCE(SUM(dv.precio_compra_unitario * dv.cantidad), 0) AS costo_total
      FROM ${DbTables.ventas} v
      LEFT JOIN ${DbTables.detalleVentas} dv
        ON dv.venta_id = v.id AND dv.${AuditCols.activo} = 1
      LEFT JOIN ${DbTables.clientes} cl ON cl.id = v.cliente_id
      WHERE v.${AuditCols.activo} = 1
        AND v.estado = ?
        AND v.fecha_venta >= ?
        AND v.fecha_venta <= ?
      GROUP BY v.id
      ORDER BY v.fecha_venta DESC, v.id DESC
      ''',
      [EstadosVenta.completada, startIso, endIso],
    );

    var ventasBrutas = 0.0;
    var totalDescuentos = 0.0;
    var ingresosNetos = 0.0;
    var costoMercaderia = 0.0;

    final porVenta = <UtilidadVentaItem>[];
    final dayBuckets = <String, _DayAccumulator>{};

    for (final row in ventaRows) {
      final subtotal = (row['subtotal'] as num).toDouble();
      final descuento = (row['descuento_global'] as num).toDouble();
      final total = (row['total'] as num).toDouble();
      final costo = MoonveFormatters.roundMoney(
        (row['costo_total'] as num).toDouble(),
      );
      final utilidad = MoonveFormatters.roundMoney(total - costo);
      final fecha = DateTime.parse(row['fecha_venta'] as String);
      final fechaDia = MoonveFormatters.date(fecha);

      ventasBrutas += subtotal;
      totalDescuentos += descuento;
      ingresosNetos += total;
      costoMercaderia += costo;

      porVenta.add(
        UtilidadVentaItem(
          ventaId: row['id'] as int,
          numeroRecibo: row['numero_recibo'] as String,
          fechaVenta: fecha,
          clienteNombre: (row['cliente_nombre'] as String?)?.trim().isNotEmpty == true
              ? (row['cliente_nombre'] as String).trim()
              : 'Consumidor Final',
          metodoPago: row['metodo_pago'] as String,
          total: total,
          costo: costo,
          utilidadNeta: utilidad,
        ),
      );

      final bucket = dayBuckets.putIfAbsent(fechaDia, () => _DayAccumulator());
      bucket.count++;
      bucket.ingresos += total;
      bucket.costo += costo;
      bucket.utilidad += utilidad;
    }

    ventasBrutas = MoonveFormatters.roundMoney(ventasBrutas);
    totalDescuentos = MoonveFormatters.roundMoney(totalDescuentos);
    ingresosNetos = MoonveFormatters.roundMoney(ingresosNetos);
    costoMercaderia = MoonveFormatters.roundMoney(costoMercaderia);
    final utilidadNeta = MoonveFormatters.roundMoney(
      ingresosNetos - costoMercaderia,
    );
    final margen = ingresosNetos > 0
        ? MoonveFormatters.roundMoney((utilidadNeta / ingresosNetos) * 100)
        : 0.0;
    final ticketPromedio = ventaRows.isNotEmpty
        ? MoonveFormatters.roundMoney(ingresosNetos / ventaRows.length)
        : 0.0;

    final porDia = dayBuckets.entries
        .map(
          (e) => UtilidadDiaItem(
            fechaTexto: e.key,
            cantidadVentas: e.value.count,
            ingresosNetos: MoonveFormatters.roundMoney(e.value.ingresos),
            costo: MoonveFormatters.roundMoney(e.value.costo),
            utilidadNeta: MoonveFormatters.roundMoney(e.value.utilidad),
          ),
        )
        .toList();

    return ReporteUtilidadesData(
      cantidadVentas: ventaRows.length,
      ventasBrutas: ventasBrutas,
      totalDescuentos: totalDescuentos,
      ingresosNetos: ingresosNetos,
      costoMercaderia: costoMercaderia,
      utilidadNeta: utilidadNeta,
      margenPorcentaje: margen,
      ticketPromedio: ticketPromedio,
      porDia: porDia,
      porVenta: porVenta,
    );
  }

  /// 2. Ranking de Productos Más Consumidos / Vendidos en el periodo.
  Future<List<ProductoMasConsumidoItem>> getProductosMasConsumidos({
    required DateTime desde,
    required DateTime hasta,
    bool ordenarPorMonto = false,
  }) async {
    final db = await _db;
    final (startIso, endIso) = _dateRangeIso(desde, hasta);
    final orderColumn = ordenarPorMonto
        ? 'monto_vendido DESC, unidades_vendidas DESC'
        : 'unidades_vendidas DESC, monto_vendido DESC';

    final rows = await db.rawQuery(
      '''
      SELECT
        p.id AS producto_id,
        p.nombre AS producto_nombre,
        mp.nombre_marca AS marca_nombre,
        c.nombre AS categoria_nombre,
        COALESCE(SUM(dv.cantidad), 0) AS unidades_vendidas,
        COALESCE(SUM(dv.total), 0) AS monto_vendido,
        COALESCE(SUM(dv.precio_compra_unitario * dv.cantidad), 0) AS costo_total
      FROM ${DbTables.detalleVentas} dv
      INNER JOIN ${DbTables.ventas} v ON v.id = dv.venta_id
      INNER JOIN ${DbTables.productos} p ON p.id = dv.producto_id
      LEFT JOIN ${DbTables.marcasProveedores} mp ON mp.id = p.marca_proveedor_id
      LEFT JOIN ${DbTables.categorias} c ON c.id = p.categoria_id
      WHERE dv.${AuditCols.activo} = 1
        AND v.${AuditCols.activo} = 1
        AND v.estado = ?
        AND v.fecha_venta >= ?
        AND v.fecha_venta <= ?
      GROUP BY p.id
      ORDER BY $orderColumn
      ''',
      [EstadosVenta.completada, startIso, endIso],
    );

    return rows.map((row) {
      final monto = MoonveFormatters.roundMoney(
        (row['monto_vendido'] as num).toDouble(),
      );
      final costo = MoonveFormatters.roundMoney(
        (row['costo_total'] as num).toDouble(),
      );
      return ProductoMasConsumidoItem(
        productoId: row['producto_id'] as int,
        productoNombre: row['producto_nombre'] as String,
        marcaNombre: row['marca_nombre'] as String?,
        categoriaNombre: row['categoria_nombre'] as String?,
        unidadesVendidas: (row['unidades_vendidas'] as num).toDouble(),
        montoVendido: monto,
        costoTotal: costo,
        utilidadBruta: MoonveFormatters.roundMoney(monto - costo),
      );
    }).toList();
  }

  /// 3. Reporte Financiero de Caja desde el libro unificado `movimientos_caja` y `cajas`.
  Future<ReporteCajaData> getReporteCaja({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final db = await _db;
    final (startIso, endIso) = _dateRangeIso(desde, hasta);

    final movRows = await db.rawQuery(
      '''
      SELECT
        mc.*,
        v.numero_recibo AS numero_recibo,
        u.nombre_usuario AS usuario_nombre
      FROM ${DbTables.movimientosCaja} mc
      LEFT JOIN ${DbTables.ventas} v ON v.id = mc.venta_id
      LEFT JOIN ${DbTables.usuarios} u ON u.id = mc.usuario_creador_id
      WHERE mc.${AuditCols.activo} = 1
        AND mc.fecha_movimiento >= ?
        AND mc.fecha_movimiento <= ?
      ORDER BY mc.fecha_movimiento DESC, mc.id DESC
      ''',
      [startIso, endIso],
    );
    final movimientos = movRows.map(MovimientoCajaModel.fromMap).toList();

    var ventasEfec = 0.0;
    var ventasQr = 0.0;
    var ventasTransf = 0.0;
    var ingresosManuales = 0.0;
    var egresosManuales = 0.0;
    var anulaciones = 0.0;
    var flujoNeto = 0.0;

    for (final m in movimientos) {
      if (m.esIngreso) {
        flujoNeto += m.monto;
      } else {
        flujoNeto -= m.monto;
      }

      if (m.origen == OrigenesMovimientoCaja.venta) {
        if (m.metodoPago == MetodosPago.efectivo) ventasEfec += m.monto;
        if (m.metodoPago == MetodosPago.qr) ventasQr += m.monto;
        if (m.metodoPago == MetodosPago.transferencia) ventasTransf += m.monto;
      } else if (m.origen == OrigenesMovimientoCaja.anulacionVenta) {
        anulaciones += m.monto;
        if (m.metodoPago == MetodosPago.efectivo) ventasEfec -= m.monto;
        if (m.metodoPago == MetodosPago.qr) ventasQr -= m.monto;
        if (m.metodoPago == MetodosPago.transferencia) ventasTransf -= m.monto;
      } else if (m.origen == OrigenesMovimientoCaja.ingresoManual) {
        ingresosManuales += m.monto;
      } else if (m.origen == OrigenesMovimientoCaja.egresoManual) {
        egresosManuales += m.monto;
      }
    }

    final cajaRows = await db.rawQuery(
      '''
      SELECT
        c.*,
        s.nombre AS sucursal_nombre,
        ua.nombre_usuario AS usuario_apertura_nombre,
        uc.nombre_usuario AS usuario_cierre_nombre
      FROM ${DbTables.cajas} c
      LEFT JOIN ${DbTables.sucursales} s ON s.id = c.sucursal_id
      LEFT JOIN ${DbTables.usuarios} ua ON ua.id = c.usuario_apertura_id
      LEFT JOIN ${DbTables.usuarios} uc ON uc.id = c.usuario_cierre_id
      WHERE c.${AuditCols.activo} = 1
        AND c.fecha_apertura >= ?
        AND c.fecha_apertura <= ?
      ORDER BY c.fecha_apertura DESC, c.id DESC
      ''',
      [startIso, endIso],
    );

    return ReporteCajaData(
      ventasEfectivo: MoonveFormatters.roundMoney(ventasEfec),
      ventasQr: MoonveFormatters.roundMoney(ventasQr),
      ventasTransferencia: MoonveFormatters.roundMoney(ventasTransf),
      ingresosManuales: MoonveFormatters.roundMoney(ingresosManuales),
      egresosManuales: MoonveFormatters.roundMoney(egresosManuales),
      anulaciones: MoonveFormatters.roundMoney(anulaciones),
      flujoNetoPeriodo: MoonveFormatters.roundMoney(flujoNeto),
      movimientos: movimientos,
      cajasPeriodo: cajaRows.map(CajaModel.fromMap).toList(),
    );
  }

  /// 4. Reporte de Alertas de Inventario (lotes vencidos/por vencer + stock bajo).
  Future<ReporteAlertasData> getReporteAlertas({DateTime? referenceDate}) async {
    final diasAlerta = await _inventarioRepo.getDiasAlertaVencimiento();
    final lotes = await _inventarioRepo.listLotes(soloConStock: true);
    final vencidos = <LoteModel>[];
    final porVencer = <LoteModel>[];

    for (final lote in lotes) {
      final estado = lote.estadoVencimiento(
        diasAlerta: diasAlerta,
        referenceDate: referenceDate,
      );
      if (estado == EstadoVencimientoLote.vencido) {
        vencidos.add(lote);
      } else if (estado == EstadoVencimientoLote.porVencer) {
        porVencer.add(lote);
      }
    }

    final stockBajo = await _productosRepo.listProductos(soloStockBajo: true);

    return ReporteAlertasData(
      diasAlerta: diasAlerta,
      lotesVencidos: vencidos,
      lotesPorVencer: porVencer,
      productosStockBajo: stockBajo,
    );
  }

  /// 5. Valorización actual del inventario (capital a costo vs valor a venta).
  Future<ReporteValorizacionData> getReporteValorizacion() async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT
        p.id AS producto_id,
        p.nombre AS producto_nombre,
        mp.nombre_marca AS marca_nombre,
        COALESCE(SUM(l.cantidad_disponible), 0) AS stock_disponible,
        COALESCE(SUM(l.cantidad_disponible * l.precio_compra), 0) AS valor_compra,
        COALESCE(SUM(l.cantidad_disponible * p.precio_venta), 0) AS valor_venta
      FROM ${DbTables.lotes} l
      INNER JOIN ${DbTables.productos} p ON p.id = l.producto_id
      LEFT JOIN ${DbTables.marcasProveedores} mp ON mp.id = p.marca_proveedor_id
      WHERE l.${AuditCols.activo} = 1
        AND p.${AuditCols.activo} = 1
        AND l.cantidad_disponible > 0
      GROUP BY p.id
      ORDER BY valor_venta DESC
    ''');

    var totalUnidades = 0.0;
    var valorCompraTotal = 0.0;
    var valorVentaTotal = 0.0;

    final items = rows.map((row) {
      final stock = (row['stock_disponible'] as num).toDouble();
      final vCompra = MoonveFormatters.roundMoney(
        (row['valor_compra'] as num).toDouble(),
      );
      final vVenta = MoonveFormatters.roundMoney(
        (row['valor_venta'] as num).toDouble(),
      );
      final potencial = MoonveFormatters.roundMoney(vVenta - vCompra);

      totalUnidades += stock;
      valorCompraTotal += vCompra;
      valorVentaTotal += vVenta;

      return ValorizacionProductoItem(
        productoId: row['producto_id'] as int,
        productoNombre: row['producto_nombre'] as String,
        marcaNombre: row['marca_nombre'] as String?,
        stockDisponible: stock,
        valorCompra: vCompra,
        valorVenta: vVenta,
        utilidadPotencial: potencial,
      );
    }).toList();

    valorCompraTotal = MoonveFormatters.roundMoney(valorCompraTotal);
    valorVentaTotal = MoonveFormatters.roundMoney(valorVentaTotal);

    return ReporteValorizacionData(
      totalProductosConStock: items.length,
      totalUnidades: totalUnidades,
      valorCompraTotal: valorCompraTotal,
      valorVentaTotal: valorVentaTotal,
      utilidadPotencial: MoonveFormatters.roundMoney(
        valorVentaTotal - valorCompraTotal,
      ),
      items: items,
    );
  }

  (String, String) _dateRangeIso(DateTime desde, DateTime hasta) {
    final start = DateTime(desde.year, desde.month, desde.day, 0, 0, 0);
    final end = DateTime(hasta.year, hasta.month, hasta.day, 23, 59, 59, 999);
    return (start.toIso8601String(), end.toIso8601String());
  }
}

class _DayAccumulator {
  int count = 0;
  double ingresos = 0;
  double costo = 0;
  double utilidad = 0;
}
