import '../../../core/models/audit_fields.dart';

/// Tipos y motivos estandarizados de movimientos de inventario (`movimientos`).
abstract final class TiposMovimiento {
  static const String ingreso = 'INGRESO';
  static const String salida = 'SALIDA';
  static const String ajustePositivo = 'AJUSTE_POSITIVO';
  static const String ajusteNegativo = 'AJUSTE_NEGATIVO';
}

abstract final class MotivosMovimiento {
  static const String compraLote = 'COMPRA_LOTE';
  static const String venta = 'VENTA';
  static const String anulacionVenta = 'ANULACION_VENTA';
  static const String mermaVencimiento = 'MERMA_VENCIMIENTO';
  static const String ajusteInventario = 'AJUSTE_INVENTARIO';
  static const String consumoInterno = 'CONSUMO_INTERNO';
  static const String devolucionProveedor = 'DEVOLUCION_PROVEEDOR';

  static const Map<String, String> etiquetasSalidaManual = {
    mermaVencimiento: 'Merma / Vencimiento',
    ajusteInventario: 'Ajuste de inventario',
    consumoInterno: 'Consumo interno',
    devolucionProveedor: 'Devolución a proveedor',
  };

  static String label(String motivo) {
    return switch (motivo) {
      compraLote => 'Ingreso / Compra de lote',
      venta => 'Venta',
      anulacionVenta => 'Anulación de venta',
      mermaVencimiento => 'Merma / Vencimiento',
      ajusteInventario => 'Ajuste de inventario',
      consumoInterno => 'Consumo interno',
      devolucionProveedor => 'Devolución a proveedor',
      _ => motivo,
    };
  }
}

/// Estado de vencimiento de un lote respecto a `diasAlerta`.
enum EstadoVencimientoLote {
  sinVencimiento,
  vigente,
  porVencer,
  vencido,
}

/// Modelo de dominio enriquecido para la entidad `lotes`.
class LoteModel {
  const LoteModel({
    required this.id,
    required this.codigoLote,
    required this.productoId,
    required this.sucursalId,
    required this.fechaCompra,
    this.fechaVencimiento,
    required this.precioCompra,
    required this.precioVenta,
    required this.cantidadInicial,
    required this.cantidadDisponible,
    this.observaciones,
    required this.audit,
    this.productoNombre,
    this.productoCodigoBarras,
    this.marcaNombre,
    this.unidadMedida,
  });

  final int id;
  final String codigoLote;
  final int productoId;
  final int sucursalId;
  final DateTime fechaCompra;
  final DateTime? fechaVencimiento;
  final double precioCompra;
  final double precioVenta;
  final double cantidadInicial;
  final double cantidadDisponible;
  final String? observaciones;
  final AuditFields audit;

  // Datos resueltos por JOIN
  final String? productoNombre;
  final String? productoCodigoBarras;
  final String? marcaNombre;
  final String? unidadMedida;

  /// Calcula el estado de vencimiento respecto a hoy y los días de alerta configurados.
  EstadoVencimientoLote estadoVencimiento({
    required int diasAlerta,
    DateTime? referenceDate,
  }) {
    final vence = fechaVencimiento;
    if (vence == null) return EstadoVencimientoLote.sinVencimiento;
    final today = referenceDate ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final venceDate = DateTime(vence.year, vence.month, vence.day);
    final diffDays = venceDate.difference(todayDate).inDays;

    if (diffDays < 0) return EstadoVencimientoLote.vencido;
    if (diffDays <= diasAlerta) return EstadoVencimientoLote.porVencer;
    return EstadoVencimientoLote.vigente;
  }

  factory LoteModel.fromMap(Map<String, Object?> map) {
    return LoteModel(
      id: map['id'] as int,
      codigoLote: map['codigo_lote'] as String,
      productoId: map['producto_id'] as int,
      sucursalId: map['sucursal_id'] as int,
      fechaCompra: DateTime.parse(map['fecha_compra'] as String),
      fechaVencimiento: map['fecha_vencimiento'] != null
          ? DateTime.parse(map['fecha_vencimiento'] as String)
          : null,
      precioCompra: (map['precio_compra'] as num).toDouble(),
      precioVenta: (map['precio_venta'] as num).toDouble(),
      cantidadInicial: (map['cantidad_inicial'] as num).toDouble(),
      cantidadDisponible: (map['cantidad_disponible'] as num).toDouble(),
      observaciones: map['observaciones'] as String?,
      audit: AuditFields.fromMap(map),
      productoNombre: map['producto_nombre'] as String?,
      productoCodigoBarras: map['producto_codigo_barras'] as String?,
      marcaNombre: map['marca_nombre'] as String?,
      unidadMedida: map['unidad_medida'] as String?,
    );
  }
}

/// Modelo de dominio enriquecido para el historial de `movimientos` (Kardex).
class MovimientoModel {
  const MovimientoModel({
    required this.id,
    required this.productoId,
    required this.loteId,
    required this.sucursalId,
    required this.tipoMovimiento,
    required this.motivo,
    required this.cantidad,
    required this.stockAnteriorLote,
    required this.stockPosteriorLote,
    required this.precioCompraUnitario,
    this.precioVentaUnitario,
    this.referenciaTipo,
    this.referenciaId,
    required this.fechaMovimiento,
    this.observaciones,
    required this.audit,
    this.productoNombre,
    this.codigoLote,
    this.usuarioNombre,
  });

  final int id;
  final int productoId;
  final int loteId;
  final int sucursalId;
  final String tipoMovimiento;
  final String motivo;
  final double cantidad;
  final double stockAnteriorLote;
  final double stockPosteriorLote;
  final double precioCompraUnitario;
  final double? precioVentaUnitario;
  final String? referenciaTipo;
  final int? referenciaId;
  final DateTime fechaMovimiento;
  final String? observaciones;
  final AuditFields audit;

  // Resueltos por JOIN
  final String? productoNombre;
  final String? codigoLote;
  final String? usuarioNombre;

  bool get esIngreso =>
      tipoMovimiento == TiposMovimiento.ingreso ||
      tipoMovimiento == TiposMovimiento.ajustePositivo;

  factory MovimientoModel.fromMap(Map<String, Object?> map) {
    return MovimientoModel(
      id: map['id'] as int,
      productoId: map['producto_id'] as int,
      loteId: map['lote_id'] as int,
      sucursalId: map['sucursal_id'] as int,
      tipoMovimiento: map['tipo_movimiento'] as String,
      motivo: map['motivo'] as String,
      cantidad: (map['cantidad'] as num).toDouble(),
      stockAnteriorLote: (map['stock_anterior_lote'] as num).toDouble(),
      stockPosteriorLote: (map['stock_posterior_lote'] as num).toDouble(),
      precioCompraUnitario: (map['precio_compra_unitario'] as num).toDouble(),
      precioVentaUnitario: (map['precio_venta_unitario'] as num?)?.toDouble(),
      referenciaTipo: map['referencia_tipo'] as String?,
      referenciaId: map['referencia_id'] as int?,
      fechaMovimiento: DateTime.parse(map['fecha_movimiento'] as String),
      observaciones: map['observaciones'] as String?,
      audit: AuditFields.fromMap(map),
      productoNombre: map['producto_nombre'] as String?,
      codigoLote: map['codigo_lote'] as String?,
      usuarioNombre: map['usuario_nombre'] as String?,
    );
  }
}

/// Resultado de un tramo descontado de un lote bajo estrategia FEFO (para Ventas).
class ConsumoLoteFefo {
  const ConsumoLoteFefo({
    required this.loteId,
    required this.codigoLote,
    required this.cantidadConsumida,
    required this.precioCompraUnitario,
  });

  final int loteId;
  final String codigoLote;
  final double cantidadConsumida;
  final double precioCompraUnitario;
}
