import '../../../core/models/audit_fields.dart';
import '../../cajas/domain/caja_models.dart';
import '../../productos/domain/producto_model.dart';

/// Estados posibles de una venta.
abstract final class EstadosVenta {
  static const String completada = 'COMPLETADA';
  static const String anulada = 'ANULADA';
}

/// Ítem en memoria del carrito del Punto de Venta.
class CartItemModel {
  const CartItemModel({
    required this.producto,
    required this.cantidad,
  });

  final ProductoModel producto;
  final double cantidad;

  double get subtotal => producto.precioVenta * cantidad;

  CartItemModel copyWith({
    ProductoModel? producto,
    double? cantidad,
  }) {
    return CartItemModel(
      producto: producto ?? this.producto,
      cantidad: cantidad ?? this.cantidad,
    );
  }
}

/// Entrada compacta de ítem a vender para `VentasRepository.registrarVenta`.
class VentaItemInput {
  const VentaItemInput({
    required this.productoId,
    required this.cantidad,
  });

  final int productoId;
  final double cantidad;
}

/// Modelo de dominio para la cabecera `ventas`.
class VentaModel {
  const VentaModel({
    required this.id,
    required this.numeroRecibo,
    required this.cajaId,
    required this.sucursalId,
    this.clienteId,
    required this.fechaVenta,
    required this.subtotal,
    required this.descuentoGlobal,
    required this.total,
    required this.metodoPago,
    required this.montoEfectivo,
    required this.montoQr,
    required this.montoTransferencia,
    this.montoRecibido,
    required this.cambioVuelto,
    required this.estado,
    this.motivoAnulacion,
    this.observaciones,
    required this.audit,
    this.clienteNombre,
    this.sucursalNombre,
    this.usuarioNombre,
  });

  final int id;
  final String numeroRecibo;
  final int cajaId;
  final int sucursalId;
  final int? clienteId;
  final DateTime fechaVenta;
  final double subtotal;
  final double descuentoGlobal;
  final double total;
  final String metodoPago;
  final double montoEfectivo;
  final double montoQr;
  final double montoTransferencia;
  final double? montoRecibido;
  final double cambioVuelto;
  final String estado;
  final String? motivoAnulacion;
  final String? observaciones;
  final AuditFields audit;

  // Campos resueltos por JOIN
  final String? clienteNombre;
  final String? sucursalNombre;
  final String? usuarioNombre;

  bool get estaCompletada => estado == EstadosVenta.completada;
  bool get estaAnulada => estado == EstadosVenta.anulada;

  factory VentaModel.fromMap(Map<String, Object?> map) {
    return VentaModel(
      id: map['id'] as int,
      numeroRecibo: map['numero_recibo'] as String,
      cajaId: map['caja_id'] as int,
      sucursalId: map['sucursal_id'] as int,
      clienteId: map['cliente_id'] as int?,
      fechaVenta: DateTime.parse(map['fecha_venta'] as String),
      subtotal: (map['subtotal'] as num).toDouble(),
      descuentoGlobal: (map['descuento_global'] as num).toDouble(),
      total: (map['total'] as num).toDouble(),
      metodoPago: map['metodo_pago'] as String,
      montoEfectivo: (map['monto_efectivo'] as num).toDouble(),
      montoQr: (map['monto_qr'] as num).toDouble(),
      montoTransferencia: (map['monto_transferencia'] as num).toDouble(),
      montoRecibido: (map['monto_recibido'] as num?)?.toDouble(),
      cambioVuelto: (map['cambio_vuelto'] as num).toDouble(),
      estado: map['estado'] as String,
      motivoAnulacion: map['motivo_anulacion'] as String?,
      observaciones: map['observaciones'] as String?,
      audit: AuditFields.fromMap(map),
      clienteNombre: map['cliente_nombre'] as String?,
      sucursalNombre: map['sucursal_nombre'] as String?,
      usuarioNombre: map['usuario_nombre'] as String?,
    );
  }
}

/// Modelo de dominio para cada línea de `detalle_ventas`.
class DetalleVentaModel {
  const DetalleVentaModel({
    required this.id,
    required this.ventaId,
    required this.productoId,
    required this.loteId,
    required this.precioCompraUnitario,
    required this.precioVentaUnitario,
    required this.cantidad,
    required this.total,
    required this.audit,
    this.productoNombre,
    this.codigoLote,
  });

  final int id;
  final int ventaId;
  final int productoId;
  final int loteId;
  final double precioCompraUnitario;
  final double precioVentaUnitario;
  final double cantidad;
  final double total;
  final AuditFields audit;

  final String? productoNombre;
  final String? codigoLote;

  double get costoTotal => precioCompraUnitario * cantidad;
  double get utilidadBruta => (precioVentaUnitario - precioCompraUnitario) * cantidad;

  factory DetalleVentaModel.fromMap(Map<String, Object?> map) {
    return DetalleVentaModel(
      id: map['id'] as int,
      ventaId: map['venta_id'] as int,
      productoId: map['producto_id'] as int,
      loteId: map['lote_id'] as int,
      precioCompraUnitario: (map['precio_compra_unitario'] as num).toDouble(),
      precioVentaUnitario: (map['precio_venta_unitario'] as num).toDouble(),
      cantidad: (map['cantidad'] as num).toDouble(),
      total: (map['total'] as num).toDouble(),
      audit: AuditFields.fromMap(map),
      productoNombre: map['producto_nombre'] as String?,
      codigoLote: map['codigo_lote'] as String?,
    );
  }
}

/// Vista completa de una venta: cabecera + detalle por lote + pagos en `movimientos_caja`.
class VentaCompletaModel {
  const VentaCompletaModel({
    required this.venta,
    required this.detalles,
    required this.pagosCaja,
  });

  final VentaModel venta;
  final List<DetalleVentaModel> detalles;
  final List<MovimientoCajaModel> pagosCaja;

  double get costoTotal =>
      detalles.fold(0, (acc, d) => acc + d.costoTotal);

  double get utilidadNeta =>
      detalles.fold<double>(0, (acc, d) => acc + d.utilidadBruta) -
      venta.descuentoGlobal;
}
