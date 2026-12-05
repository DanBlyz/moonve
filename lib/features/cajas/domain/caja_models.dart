import '../../../core/models/audit_fields.dart';

/// Estados posibles de un turno de caja.
abstract final class EstadosCaja {
  static const String abierta = 'ABIERTA';
  static const String cerrada = 'CERRADA';
}

/// Métodos de pago aceptados en Moonve (`ADR-007`).
abstract final class MetodosPago {
  static const String efectivo = 'EFECTIVO';
  static const String qr = 'QR';
  static const String transferencia = 'TRANSFERENCIA';
  static const String mixto = 'MIXTO';

  static const List<String> individuales = [efectivo, qr, transferencia];

  static String label(String metodo) {
    return switch (metodo) {
      efectivo => 'Efectivo',
      qr => 'QR',
      transferencia => 'Transferencia',
      mixto => 'Pago Mixto',
      _ => metodo,
    };
  }
}

/// Tipos de flujo financiero en `movimientos_caja`.
abstract final class TiposMovimientoCaja {
  static const String ingreso = 'INGRESO';
  static const String egreso = 'EGRESO';
}

/// Orígenes estandarizados de `movimientos_caja` (`ADR-007`).
abstract final class OrigenesMovimientoCaja {
  static const String venta = 'VENTA';
  static const String anulacionVenta = 'ANULACION_VENTA';
  static const String ingresoManual = 'INGRESO_MANUAL';
  static const String egresoManual = 'EGRESO_MANUAL';

  static String label(String origen) {
    return switch (origen) {
      venta => 'Venta',
      anulacionVenta => 'Anulación de venta',
      ingresoManual => 'Ingreso manual',
      egresoManual => 'Egreso / Gasto manual',
      _ => origen,
    };
  }
}

/// Modelo de dominio para la entidad `cajas`.
class CajaModel {
  const CajaModel({
    required this.id,
    required this.sucursalId,
    required this.usuarioAperturaId,
    required this.fechaApertura,
    required this.montoAperturaEfectivo,
    required this.totalEfectivo,
    required this.totalQr,
    required this.totalTransferencia,
    required this.totalIngresosManuales,
    required this.totalEgresosManuales,
    required this.montoCierreEfectivoEsperado,
    required this.montoCierreTotalEsperado,
    this.montoCierreRealEfectivo,
    this.diferenciaEfectivo,
    this.usuarioCierreId,
    this.fechaCierre,
    required this.estado,
    this.observaciones,
    required this.audit,
    this.sucursalNombre,
    this.usuarioAperturaNombre,
    this.usuarioCierreNombre,
  });

  final int id;
  final int sucursalId;
  final int usuarioAperturaId;
  final DateTime fechaApertura;
  final double montoAperturaEfectivo;
  final double totalEfectivo;
  final double totalQr;
  final double totalTransferencia;
  final double totalIngresosManuales;
  final double totalEgresosManuales;
  final double montoCierreEfectivoEsperado;
  final double montoCierreTotalEsperado;
  final double? montoCierreRealEfectivo;
  final double? diferenciaEfectivo;
  final int? usuarioCierreId;
  final DateTime? fechaCierre;
  final String estado;
  final String? observaciones;
  final AuditFields audit;

  // Resueltos por JOIN
  final String? sucursalNombre;
  final String? usuarioAperturaNombre;
  final String? usuarioCierreNombre;

  bool get estaAbierta => estado == EstadosCaja.abierta;
  double get totalVentas => totalEfectivo + totalQr + totalTransferencia;

  factory CajaModel.fromMap(Map<String, Object?> map) {
    return CajaModel(
      id: map['id'] as int,
      sucursalId: map['sucursal_id'] as int,
      usuarioAperturaId: map['usuario_apertura_id'] as int,
      fechaApertura: DateTime.parse(map['fecha_apertura'] as String),
      montoAperturaEfectivo:
          (map['monto_apertura_efectivo'] as num).toDouble(),
      totalEfectivo: (map['total_efectivo'] as num).toDouble(),
      totalQr: (map['total_qr'] as num).toDouble(),
      totalTransferencia: (map['total_transferencia'] as num).toDouble(),
      totalIngresosManuales:
          (map['total_ingresos_manuales'] as num).toDouble(),
      totalEgresosManuales: (map['total_egresos_manuales'] as num).toDouble(),
      montoCierreEfectivoEsperado:
          (map['monto_cierre_efectivo_esperado'] as num).toDouble(),
      montoCierreTotalEsperado:
          (map['monto_cierre_total_esperado'] as num).toDouble(),
      montoCierreRealEfectivo:
          (map['monto_cierre_real_efectivo'] as num?)?.toDouble(),
      diferenciaEfectivo: (map['diferencia_efectivo'] as num?)?.toDouble(),
      usuarioCierreId: map['usuario_cierre_id'] as int?,
      fechaCierre: map['fecha_cierre'] != null
          ? DateTime.parse(map['fecha_cierre'] as String)
          : null,
      estado: map['estado'] as String,
      observaciones: map['observaciones'] as String?,
      audit: AuditFields.fromMap(map),
      sucursalNombre: map['sucursal_nombre'] as String?,
      usuarioAperturaNombre: map['usuario_apertura_nombre'] as String?,
      usuarioCierreNombre: map['usuario_cierre_nombre'] as String?,
    );
  }
}

/// Modelo de dominio para el libro financiero unificado `movimientos_caja`.
class MovimientoCajaModel {
  const MovimientoCajaModel({
    required this.id,
    required this.cajaId,
    this.ventaId,
    required this.tipo,
    required this.origen,
    required this.metodoPago,
    required this.monto,
    required this.descripcion,
    required this.fechaMovimiento,
    required this.audit,
    this.numeroRecibo,
    this.usuarioNombre,
  });

  final int id;
  final int cajaId;
  final int? ventaId;
  final String tipo;
  final String origen;
  final String metodoPago;
  final double monto;
  final String descripcion;
  final DateTime fechaMovimiento;
  final AuditFields audit;

  // Resueltos por JOIN
  final String? numeroRecibo;
  final String? usuarioNombre;

  bool get esIngreso => tipo == TiposMovimientoCaja.ingreso;

  factory MovimientoCajaModel.fromMap(Map<String, Object?> map) {
    return MovimientoCajaModel(
      id: map['id'] as int,
      cajaId: map['caja_id'] as int,
      ventaId: map['venta_id'] as int?,
      tipo: map['tipo'] as String,
      origen: map['origen'] as String,
      metodoPago: map['metodo_pago'] as String,
      monto: (map['monto'] as num).toDouble(),
      descripcion: map['descripcion'] as String,
      fechaMovimiento: DateTime.parse(map['fecha_movimiento'] as String),
      audit: AuditFields.fromMap(map),
      numeroRecibo: map['numero_recibo'] as String?,
      usuarioNombre: map['usuario_nombre'] as String?,
    );
  }
}
