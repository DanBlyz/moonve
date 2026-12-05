import '../../cajas/domain/caja_models.dart';
import '../../inventario/domain/inventario_models.dart';
import '../../productos/domain/producto_model.dart';

/// Metadatos de sucursal y contexto para encabezados de reportes y PDFs.
class ReporteContexto {
  const ReporteContexto({
    required this.sucursalNombre,
    required this.sucursalDireccion,
    this.sucursalTelefono,
    this.sucursalNit,
    required this.desde,
    required this.hasta,
    required this.usuarioGenerador,
  });

  final String sucursalNombre;
  final String sucursalDireccion;
  final String? sucursalTelefono;
  final String? sucursalNit;
  final DateTime desde;
  final DateTime hasta;
  final String usuarioGenerador;
}

/// 1. Resumen de utilidades del periodo.
class ReporteUtilidadesData {
  const ReporteUtilidadesData({
    required this.cantidadVentas,
    required this.ventasBrutas,
    required this.totalDescuentos,
    required this.ingresosNetos,
    required this.costoMercaderia,
    required this.utilidadNeta,
    required this.margenPorcentaje,
    required this.ticketPromedio,
    required this.porDia,
    required this.porVenta,
  });

  final int cantidadVentas;
  final double ventasBrutas;
  final double totalDescuentos;
  final double ingresosNetos;
  final double costoMercaderia;
  final double utilidadNeta;
  final double margenPorcentaje;
  final double ticketPromedio;
  final List<UtilidadDiaItem> porDia;
  final List<UtilidadVentaItem> porVenta;
}

class UtilidadDiaItem {
  const UtilidadDiaItem({
    required this.fechaTexto,
    required this.cantidadVentas,
    required this.ingresosNetos,
    required this.costo,
    required this.utilidadNeta,
  });

  final String fechaTexto;
  final int cantidadVentas;
  final double ingresosNetos;
  final double costo;
  final double utilidadNeta;
}

class UtilidadVentaItem {
  const UtilidadVentaItem({
    required this.ventaId,
    required this.numeroRecibo,
    required this.fechaVenta,
    required this.clienteNombre,
    required this.metodoPago,
    required this.total,
    required this.costo,
    required this.utilidadNeta,
  });

  final int ventaId;
  final String numeroRecibo;
  final DateTime fechaVenta;
  final String clienteNombre;
  final String metodoPago;
  final double total;
  final double costo;
  final double utilidadNeta;
}

/// 2. Ranking de productos más consumidos / vendidos.
class ProductoMasConsumidoItem {
  const ProductoMasConsumidoItem({
    required this.productoId,
    required this.productoNombre,
    this.marcaNombre,
    this.categoriaNombre,
    required this.unidadesVendidas,
    required this.montoVendido,
    required this.costoTotal,
    required this.utilidadBruta,
  });

  final int productoId;
  final String productoNombre;
  final String? marcaNombre;
  final String? categoriaNombre;
  final double unidadesVendidas;
  final double montoVendido;
  final double costoTotal;
  final double utilidadBruta;
}

/// 3. Consolidado financiero de caja (`movimientos_caja` + `cajas`).
class ReporteCajaData {
  const ReporteCajaData({
    required this.ventasEfectivo,
    required this.ventasQr,
    required this.ventasTransferencia,
    required this.ingresosManuales,
    required this.egresosManuales,
    required this.anulaciones,
    required this.flujoNetoPeriodo,
    required this.movimientos,
    required this.cajasPeriodo,
  });

  final double ventasEfectivo;
  final double ventasQr;
  final double ventasTransferencia;
  final double ingresosManuales;
  final double egresosManuales;
  final double anulaciones;
  final double flujoNetoPeriodo;
  final List<MovimientoCajaModel> movimientos;
  final List<CajaModel> cajasPeriodo;

  double get totalVentasMetodos =>
      ventasEfectivo + ventasQr + ventasTransferencia;
}

/// 4. Alertas de inventario (lotes vencidos/por vencer + stock bajo).
class ReporteAlertasData {
  const ReporteAlertasData({
    required this.diasAlerta,
    required this.lotesVencidos,
    required this.lotesPorVencer,
    required this.productosStockBajo,
  });

  final int diasAlerta;
  final List<LoteModel> lotesVencidos;
  final List<LoteModel> lotesPorVencer;
  final List<ProductoModel> productosStockBajo;

  int get totalAlertas =>
      lotesVencidos.length + lotesPorVencer.length + productosStockBajo.length;
}

/// 5. Valorización de inventario actual (a costo de compra vs precio de venta).
class ReporteValorizacionData {
  const ReporteValorizacionData({
    required this.totalProductosConStock,
    required this.totalUnidades,
    required this.valorCompraTotal,
    required this.valorVentaTotal,
    required this.utilidadPotencial,
    required this.items,
  });

  final int totalProductosConStock;
  final double totalUnidades;
  final double valorCompraTotal;
  final double valorVentaTotal;
  final double utilidadPotencial;
  final List<ValorizacionProductoItem> items;
}

class ValorizacionProductoItem {
  const ValorizacionProductoItem({
    required this.productoId,
    required this.productoNombre,
    this.marcaNombre,
    required this.stockDisponible,
    required this.valorCompra,
    required this.valorVenta,
    required this.utilidadPotencial,
  });

  final int productoId;
  final String productoNombre;
  final String? marcaNombre;
  final double stockDisponible;
  final double valorCompra;
  final double valorVenta;
  final double utilidadPotencial;
}
