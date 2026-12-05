import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/utils/formatters.dart';
import '../../cajas/domain/caja_models.dart';
import '../domain/reportes_models.dart';

/// Generador local de reportes en formato PDF con identidad morada Moonve (`ADR-008`).
///
/// Funciona 100% offline y permite descarga directa en Web/Edge y compartir/guardar
/// en Android/iOS mediante `Printing.sharePdf`.
class ReportesPdfService {
  const ReportesPdfService();

  static const PdfColor _primary = PdfColor.fromInt(0xFF6D28D9);
  static const PdfColor _primarySoft = PdfColor.fromInt(0xFFEDE9FE);
  static const PdfColor _rowAlt = PdfColor.fromInt(0xFFF8F7FC);
  static const PdfColor _border = PdfColor.fromInt(0xFFD9D3EA);
  static const PdfColor _textMuted = PdfColor.fromInt(0xFF645E78);

  /// Dispara la descarga (en Web/Edge) o diálogo de guardado/compartición (en Android/iOS).
  Future<void> downloadOrShare({
    required Uint8List bytes,
    required String filename,
  }) async {
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }

  /// 1. PDF de Reporte de Utilidades.
  Future<Uint8List> buildUtilidadesPdf({
    required ReporteContexto contexto,
    required ReporteUtilidadesData data,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _buildHeader(
          contexto: contexto,
          titulo: 'Reporte de Utilidades',
          mostrarPeriodo: true,
        ),
        footer: _buildFooter,
        build: (_) => [
          _buildKpiRow([
            ('Ingresos Netos', MoonveFormatters.money(data.ingresosNetos)),
            ('Costo Mercadería', MoonveFormatters.money(data.costoMercaderia)),
            ('Utilidad Neta', MoonveFormatters.money(data.utilidadNeta)),
            ('Margen', '${data.margenPorcentaje.toStringAsFixed(1)}%'),
          ]),
          pw.SizedBox(height: 10),
          _buildKpiRow([
            ('Ventas Completadas', '${data.cantidadVentas}'),
            ('Ventas Brutas', MoonveFormatters.money(data.ventasBrutas)),
            ('Descuentos Fijos', MoonveFormatters.money(data.totalDescuentos)),
            ('Ticket Promedio', MoonveFormatters.money(data.ticketPromedio)),
          ]),
          pw.SizedBox(height: 18),
          _sectionTitle('Resumen por día'),
          if (data.porDia.isEmpty)
            pw.Text('No existen ventas completadas en el periodo.')
          else
            _styledTable(
              headers: ['Fecha', 'Ventas', 'Ingresos (Bs)', 'Costo (Bs)', 'Utilidad (Bs)'],
              rows: data.porDia
                  .map(
                    (d) => [
                      d.fechaTexto,
                      '${d.cantidadVentas}',
                      MoonveFormatters.money(d.ingresosNetos),
                      MoonveFormatters.money(d.costo),
                      MoonveFormatters.money(d.utilidadNeta),
                    ],
                  )
                  .toList(),
            ),
          pw.SizedBox(height: 18),
          _sectionTitle('Detalle por venta'),
          if (data.porVenta.isEmpty)
            pw.Text('Sin ventas registradas.')
          else
            _styledTable(
              headers: ['Recibo', 'Fecha', 'Cliente', 'Pago', 'Total', 'Costo', 'Utilidad'],
              rows: data.porVenta
                  .map(
                    (v) => [
                      v.numeroRecibo,
                      MoonveFormatters.dateTime(v.fechaVenta),
                      v.clienteNombre,
                      MetodosPago.label(v.metodoPago),
                      MoonveFormatters.money(v.total),
                      MoonveFormatters.money(v.costo),
                      MoonveFormatters.money(v.utilidadNeta),
                    ],
                  )
                  .toList(),
            ),
        ],
      ),
    );
    return doc.save();
  }

  /// 2. PDF de Productos Más Consumidos / Vendidos.
  Future<Uint8List> buildMasConsumidosPdf({
    required ReporteContexto contexto,
    required List<ProductoMasConsumidoItem> items,
  }) async {
    final totalUnidades = items.fold<double>(
      0,
      (sum, i) => sum + i.unidadesVendidas,
    );
    final totalVendido = items.fold<double>(
      0,
      (sum, i) => sum + i.montoVendido,
    );
    final totalUtilidad = items.fold<double>(
      0,
      (sum, i) => sum + i.utilidadBruta,
    );

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _buildHeader(
          contexto: contexto,
          titulo: 'Productos Más Consumidos',
          mostrarPeriodo: true,
        ),
        footer: _buildFooter,
        build: (_) => [
          _buildKpiRow([
            ('Productos vendidos', '${items.length}'),
            ('Unidades totales', _formatQty(totalUnidades)),
            ('Monto vendido', MoonveFormatters.money(totalVendido)),
            ('Utilidad bruta', MoonveFormatters.money(totalUtilidad)),
          ]),
          pw.SizedBox(height: 18),
          _sectionTitle('Ranking de productos'),
          if (items.isEmpty)
            pw.Text('No se registraron productos vendidos en el periodo.')
          else
            _styledTable(
              headers: ['#', 'Producto', 'Marca', 'Unidades', 'Vendido', 'Costo', 'Utilidad'],
              rows: [
                for (var i = 0; i < items.length; i++)
                  [
                    '${i + 1}',
                    items[i].productoNombre,
                    items[i].marcaNombre ?? '-',
                    _formatQty(items[i].unidadesVendidas),
                    MoonveFormatters.money(items[i].montoVendido),
                    MoonveFormatters.money(items[i].costoTotal),
                    MoonveFormatters.money(items[i].utilidadBruta),
                  ],
              ],
            ),
        ],
      ),
    );
    return doc.save();
  }

  /// 3. PDF de Movimientos y Cierres de Caja (`movimientos_caja` + `cajas`).
  Future<Uint8List> buildCajaPdf({
    required ReporteContexto contexto,
    required ReporteCajaData data,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _buildHeader(
          contexto: contexto,
          titulo: 'Reporte Financiero de Cajas',
          mostrarPeriodo: true,
        ),
        footer: _buildFooter,
        build: (_) => [
          _buildKpiRow([
            ('Ventas Efectivo', MoonveFormatters.money(data.ventasEfectivo)),
            ('Ventas QR', MoonveFormatters.money(data.ventasQr)),
            ('Transferencia', MoonveFormatters.money(data.ventasTransferencia)),
            ('Flujo Neto', MoonveFormatters.money(data.flujoNetoPeriodo)),
          ]),
          pw.SizedBox(height: 10),
          _buildKpiRow([
            ('Total Ventas', MoonveFormatters.money(data.totalVentasMetodos)),
            ('Ingresos Manuales', MoonveFormatters.money(data.ingresosManuales)),
            ('Egresos Manuales', MoonveFormatters.money(data.egresosManuales)),
            ('Anulaciones', MoonveFormatters.money(data.anulaciones)),
          ]),
          pw.SizedBox(height: 18),
          _sectionTitle('Turnos de Caja del Periodo'),
          if (data.cajasPeriodo.isEmpty)
            pw.Text('Sin turnos de caja abiertos en este periodo.')
          else
            _styledTable(
              headers: ['Caja', 'Apertura', 'Estado', 'Inicial', 'Total Esperado', 'Real Efec.', 'Dif.'],
              rows: data.cajasPeriodo
                  .map(
                    (c) => [
                      '#${c.id}',
                      MoonveFormatters.dateTime(c.fechaApertura),
                      c.estado,
                      MoonveFormatters.money(c.montoAperturaEfectivo),
                      MoonveFormatters.money(c.montoCierreTotalEsperado),
                      c.montoCierreRealEfectivo != null
                          ? MoonveFormatters.money(c.montoCierreRealEfectivo!)
                          : '-',
                      c.diferenciaEfectivo != null
                          ? MoonveFormatters.money(c.diferenciaEfectivo!)
                          : '-',
                    ],
                  )
                  .toList(),
            ),
          pw.SizedBox(height: 18),
          _sectionTitle('Movimientos de Caja (Libro Unificado)'),
          if (data.movimientos.isEmpty)
            pw.Text('No se registran movimientos financieros en el periodo.')
          else
            _styledTable(
              headers: ['Fecha', 'Tipo', 'Método', 'Recibo', 'Descripción', 'Monto'],
              rows: data.movimientos
                  .map(
                    (m) => [
                      MoonveFormatters.dateTime(m.fechaMovimiento),
                      m.esIngreso ? 'INGRESO' : 'EGRESO',
                      MetodosPago.label(m.metodoPago),
                      m.numeroRecibo ?? '-',
                      m.descripcion,
                      '${m.esIngreso ? '+' : '-'}${MoonveFormatters.money(m.monto)}',
                    ],
                  )
                  .toList(),
            ),
        ],
      ),
    );
    return doc.save();
  }

  /// 4. PDF de Alertas de Inventario (lotes vencidos/por vencer + stock bajo).
  Future<Uint8List> buildAlertasPdf({
    required ReporteContexto contexto,
    required ReporteAlertasData data,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _buildHeader(
          contexto: contexto,
          titulo: 'Alertas de Inventario y Vencimientos',
          mostrarPeriodo: false,
        ),
        footer: _buildFooter,
        build: (_) => [
          _buildKpiRow([
            ('Lotes Vencidos', '${data.lotesVencidos.length}'),
            ('Por Vencer (${data.diasAlerta} d)', '${data.lotesPorVencer.length}'),
            ('Stock Bajo / Agotado', '${data.productosStockBajo.length}'),
            ('Total Alertas', '${data.totalAlertas}'),
          ]),
          pw.SizedBox(height: 18),
          _sectionTitle('Lotes Vencidos'),
          if (data.lotesVencidos.isEmpty)
            pw.Text('Sin lotes vencidos con stock.')
          else
            _styledTable(
              headers: ['Producto', 'Lote', 'Vencimiento', 'Disponible', 'Costo Unit.'],
              rows: data.lotesVencidos
                  .map(
                    (l) => [
                      l.productoNombre ?? '-',
                      l.codigoLote,
                      l.fechaVencimiento != null
                          ? MoonveFormatters.date(l.fechaVencimiento!)
                          : '-',
                      _formatQty(l.cantidadDisponible),
                      MoonveFormatters.money(l.precioCompra),
                    ],
                  )
                  .toList(),
            ),
          pw.SizedBox(height: 18),
          _sectionTitle('Lotes Próximos a Vencer (en ${data.diasAlerta} días)'),
          if (data.lotesPorVencer.isEmpty)
            pw.Text('Sin lotes próximos a vencer.')
          else
            _styledTable(
              headers: ['Producto', 'Lote', 'Vencimiento', 'Disponible', 'Precio Venta'],
              rows: data.lotesPorVencer
                  .map(
                    (l) => [
                      l.productoNombre ?? '-',
                      l.codigoLote,
                      l.fechaVencimiento != null
                          ? MoonveFormatters.date(l.fechaVencimiento!)
                          : '-',
                      _formatQty(l.cantidadDisponible),
                      MoonveFormatters.money(l.precioVenta),
                    ],
                  )
                  .toList(),
            ),
          pw.SizedBox(height: 18),
          _sectionTitle('Productos con Stock Bajo o Agotado'),
          if (data.productosStockBajo.isEmpty)
            pw.Text('Todos los productos están sobre su stock mínimo.')
          else
            _styledTable(
              headers: ['Producto', 'Marca', 'Stock Actual', 'Stock Mínimo', 'Precio Venta'],
              rows: data.productosStockBajo
                  .map(
                    (p) => [
                      p.nombre,
                      p.marcaNombre ?? '-',
                      _formatQty(p.stockActual),
                      _formatQty(p.stockMinimo),
                      MoonveFormatters.money(p.precioVenta),
                    ],
                  )
                  .toList(),
            ),
        ],
      ),
    );
    return doc.save();
  }

  /// 5. PDF de Valorización de Inventario.
  Future<Uint8List> buildValorizacionPdf({
    required ReporteContexto contexto,
    required ReporteValorizacionData data,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _buildHeader(
          contexto: contexto,
          titulo: 'Valorización Actual de Inventario',
          mostrarPeriodo: false,
        ),
        footer: _buildFooter,
        build: (_) => [
          _buildKpiRow([
            ('Productos con Stock', '${data.totalProductosConStock}'),
            ('Capital (Compra)', MoonveFormatters.money(data.valorCompraTotal)),
            ('Valor Estimado Venta', MoonveFormatters.money(data.valorVentaTotal)),
            ('Utilidad Potencial', MoonveFormatters.money(data.utilidadPotencial)),
          ]),
          pw.SizedBox(height: 18),
          _sectionTitle('Detalle de Inventario Valorizado'),
          if (data.items.isEmpty)
            pw.Text('No hay mercadería disponible en inventario.')
          else
            _styledTable(
              headers: ['Producto', 'Marca', 'Stock', 'Valor Compra', 'Valor Venta', 'Utilidad Pot.'],
              rows: data.items
                  .map(
                    (i) => [
                      i.productoNombre,
                      i.marcaNombre ?? '-',
                      _formatQty(i.stockDisponible),
                      MoonveFormatters.money(i.valorCompra),
                      MoonveFormatters.money(i.valorVenta),
                      MoonveFormatters.money(i.utilidadPotencial),
                    ],
                  )
                  .toList(),
            ),
        ],
      ),
    );
    return doc.save();
  }

  /// 6. PDF Ejecutivo Consolidado del Periodo.
  Future<Uint8List> buildResumenGeneralPdf({
    required ReporteContexto contexto,
    required ReporteUtilidadesData utilidades,
    required List<ProductoMasConsumidoItem> topProductos,
    required ReporteCajaData caja,
    required ReporteAlertasData alertas,
    required ReporteValorizacionData valorizacion,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(28),
        header: (_) => _buildHeader(
          contexto: contexto,
          titulo: 'Reporte General Ejecutivo',
          mostrarPeriodo: true,
        ),
        footer: _buildFooter,
        build: (_) => [
          _sectionTitle('1. Rentabilidad y Ventas'),
          _buildKpiRow([
            ('Ventas', '${utilidades.cantidadVentas}'),
            ('Ingresos Netos', MoonveFormatters.money(utilidades.ingresosNetos)),
            ('Costo Mercadería', MoonveFormatters.money(utilidades.costoMercaderia)),
            ('Utilidad Neta', MoonveFormatters.money(utilidades.utilidadNeta)),
          ]),
          pw.SizedBox(height: 14),
          _sectionTitle('2. Recaudación por Método de Pago (Caja)'),
          _buildKpiRow([
            ('Efectivo', MoonveFormatters.money(caja.ventasEfectivo)),
            ('QR', MoonveFormatters.money(caja.ventasQr)),
            ('Transferencia', MoonveFormatters.money(caja.ventasTransferencia)),
            ('Flujo Neto', MoonveFormatters.money(caja.flujoNetoPeriodo)),
          ]),
          pw.SizedBox(height: 14),
          _sectionTitle('3. Top 10 Productos Más Consumidos'),
          if (topProductos.isEmpty)
            pw.Text('Sin ventas en el periodo.')
          else
            _styledTable(
              headers: ['#', 'Producto', 'Unidades', 'Monto Vendido', 'Utilidad'],
              rows: [
                for (var i = 0; i < topProductos.take(10).length; i++)
                  [
                    '${i + 1}',
                    topProductos[i].productoNombre,
                    _formatQty(topProductos[i].unidadesVendidas),
                    MoonveFormatters.money(topProductos[i].montoVendido),
                    MoonveFormatters.money(topProductos[i].utilidadBruta),
                  ],
              ],
            ),
          pw.SizedBox(height: 14),
          _sectionTitle('4. Estado y Valorización de Inventario'),
          _buildKpiRow([
            ('Capital Compra', MoonveFormatters.money(valorizacion.valorCompraTotal)),
            ('Valor Venta', MoonveFormatters.money(valorizacion.valorVentaTotal)),
            ('Alertas Vencimiento', '${alertas.lotesVencidos.length + alertas.lotesPorVencer.length}'),
            ('Stock Bajo', '${alertas.productosStockBajo.length}'),
          ]),
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _buildHeader({
    required ReporteContexto contexto,
    required String titulo,
    required bool mostrarPeriodo,
  }) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 16),
      padding: const pw.EdgeInsets.only(bottom: 10),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _primary, width: 2)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'MOONVE - ${contexto.sucursalNombre}',
                  style: pw.TextStyle(
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                    color: _primary,
                  ),
                ),
                if (contexto.sucursalDireccion.isNotEmpty)
                  pw.Text(
                    contexto.sucursalDireccion,
                    style: const pw.TextStyle(fontSize: 9, color: _textMuted),
                  ),
                if (contexto.sucursalTelefono != null ||
                    contexto.sucursalNit != null)
                  pw.Text(
                    [
                      if (contexto.sucursalTelefono != null)
                        'Tel: ${contexto.sucursalTelefono}',
                      if (contexto.sucursalNit != null)
                        'NIT: ${contexto.sucursalNit}',
                    ].join(' | '),
                    style: const pw.TextStyle(fontSize: 9, color: _textMuted),
                  ),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text(
                titulo,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (mostrarPeriodo)
                pw.Text(
                  'Periodo: ${MoonveFormatters.date(contexto.desde)} - ${MoonveFormatters.date(contexto.hasta)}',
                  style: const pw.TextStyle(fontSize: 9, color: _textMuted),
                ),
              pw.Text(
                'Generado: ${MoonveFormatters.dateTime(DateTime.now())} (@${contexto.usuarioGenerador})',
                style: const pw.TextStyle(fontSize: 8, color: _textMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  pw.Widget _buildFooter(pw.Context context) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Moonve - Inventario y Ventas (Moneda: Bs)',
            style: const pw.TextStyle(fontSize: 8, color: _textMuted),
          ),
          pw.Text(
            'Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: _textMuted),
          ),
        ],
      ),
    );
  }

  pw.Widget _sectionTitle(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 11,
          fontWeight: pw.FontWeight.bold,
          color: _primary,
        ),
      ),
    );
  }

  pw.Widget _buildKpiRow(List<(String, String)> items) {
    return pw.Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: _primarySoft,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    items[i].$1,
                    style: const pw.TextStyle(fontSize: 8, color: _textMuted),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    items[i].$2,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: _primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (i < items.length - 1) pw.SizedBox(width: 8),
        ],
      ],
    );
  }

  pw.Widget _styledTable({
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      headerStyle: pw.TextStyle(
        fontSize: 9,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(color: _primary),
      cellStyle: const pw.TextStyle(fontSize: 8.5),
      oddRowDecoration: const pw.BoxDecoration(color: _rowAlt),
      border: pw.TableBorder.all(color: _border, width: 0.5),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
