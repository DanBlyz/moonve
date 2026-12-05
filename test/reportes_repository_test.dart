import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/cajas/data/cajas_repository.dart';
import 'package:moonve/features/cajas/domain/caja_models.dart';
import 'package:moonve/features/catalogos/data/catalogos_repository.dart';
import 'package:moonve/features/inventario/data/inventario_repository.dart';
import 'package:moonve/features/productos/data/productos_repository.dart';
import 'package:moonve/features/reportes/data/reportes_pdf_service.dart';
import 'package:moonve/features/reportes/data/reportes_repository.dart';
import 'package:moonve/features/ventas/data/ventas_repository.dart';
import 'package:moonve/features/ventas/domain/venta_models.dart';

void main() {
  late DatabaseHelper dbHelper;
  late CatalogosRepository catalogosRepo;
  late ProductosRepository productosRepo;
  late InventarioRepository inventarioRepo;
  late CajasRepository cajasRepo;
  late VentasRepository ventasRepo;
  late ReportesRepository reportesRepo;
  const pdfService = ReportesPdfService();

  setUp(() {
    dbHelper = DatabaseHelper.forTest();
    catalogosRepo = CatalogosRepository(dbHelper: dbHelper);
    productosRepo = ProductosRepository(dbHelper: dbHelper);
    inventarioRepo = InventarioRepository(dbHelper: dbHelper);
    cajasRepo = CajasRepository(dbHelper: dbHelper);
    ventasRepo = VentasRepository(
      dbHelper: dbHelper,
      inventarioRepo: inventarioRepo,
      cajasRepo: cajasRepo,
    );
    reportesRepo = ReportesRepository(
      dbHelper: dbHelper,
      inventarioRepo: inventarioRepo,
      productosRepo: productosRepo,
    );
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('ReportesRepository + ReportesPdfService con SQLite real (FFI)', () {
    test(
      'calcula utilidades, más consumidos, caja, alertas, valorización y genera los 6 PDFs válidos',
      () async {
        final marca = await catalogosRepo.createMarcaProveedor(
          actorUserId: 1,
          nombreMarca: 'PIL',
          nombreEmpresa: 'PIL Andina',
          nombreProveedor: 'Carlos',
        );
        final prodA = await productosRepo.createProducto(
          actorUserId: 1,
          nombre: 'Leche Entera 1L',
          marcaProveedorId: marca.id,
          precioCompra: 5.00,
          precioVenta: 8.00,
          stockMinimo: 5,
        );
        final prodB = await productosRepo.createProducto(
          actorUserId: 1,
          nombre: 'Queso Criollo',
          marcaProveedorId: marca.id,
          precioCompra: 15.00,
          precioVenta: 22.00,
          stockMinimo: 3,
        );

        final today = DateTime.now();
        // Lote próximo a vencer para prodA (en 10 días), 6 unidades.
        await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prodA.id,
          fechaCompra: today,
          fechaVencimiento: today.add(const Duration(days: 10)),
          precioCompra: 5.00,
          precioVenta: 8.00,
          cantidad: 6,
        );
        // Lote vencido para prodB (ayer), 2 unidades.
        await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prodB.id,
          fechaCompra: today.subtract(const Duration(days: 20)),
          fechaVencimiento: today.subtract(const Duration(days: 1)),
          precioCompra: 15.00,
          precioVenta: 22.00,
          cantidad: 2,
        );

        final caja = await cajasRepo.abrirCaja(
          actorUserId: 1,
          montoAperturaEfectivo: 100.00,
        );

        // Venta 1 completada: 4 prodA (4*8 = 32) + 1 prodB (22) = 54 Bs, descuento 4 -> Total 50 Bs.
        // Pago mixto: 30 Efectivo + 20 QR. Costo: 4*5 + 1*15 = 35 Bs -> Utilidad = 50 - 35 = 15 Bs.
        await ventasRepo.registrarVenta(
          actorUserId: 1,
          items: [
            VentaItemInput(productoId: prodA.id, cantidad: 4),
            VentaItemInput(productoId: prodB.id, cantidad: 1),
          ],
          descuentoGlobal: 4.00,
          montoEfectivo: 30.00,
          montoQr: 20.00,
        );

        // Venta 2 anulada: no debe sumar en utilidades ni en top consumidos.
        final venta2 = await ventasRepo.registrarVenta(
          actorUserId: 1,
          items: [VentaItemInput(productoId: prodA.id, cantidad: 1)],
          montoTransferencia: 8.00,
        );
        await ventasRepo.anularVenta(
          actorUserId: 1,
          ventaId: venta2.venta.id,
          motivo: 'Prueba anulada',
        );

        // Gasto manual en efectivo de 10 Bs.
        await cajasRepo.registrarMovimientoManual(
          actorUserId: 1,
          cajaId: caja.id,
          tipo: TiposMovimientoCaja.egreso,
          metodoPago: MetodosPago.efectivo,
          monto: 10.00,
          descripcion: 'Bolsas',
        );

        final desde = today.subtract(const Duration(days: 1));
        final hasta = today.add(const Duration(days: 1));

        // 1. Utilidades
        final utilidades = await reportesRepo.getReporteUtilidades(
          desde: desde,
          hasta: hasta,
        );
        expect(utilidades.cantidadVentas, 1);
        expect(utilidades.ventasBrutas, 54.00);
        expect(utilidades.totalDescuentos, 4.00);
        expect(utilidades.ingresosNetos, 50.00);
        expect(utilidades.costoMercaderia, 35.00);
        expect(utilidades.utilidadNeta, 15.00);
        expect(utilidades.margenPorcentaje, 30.0);

        // 2. Más consumidos
        final top = await reportesRepo.getProductosMasConsumidos(
          desde: desde,
          hasta: hasta,
        );
        expect(top.length, 2);
        expect(top.first.productoId, prodA.id);
        expect(top.first.unidadesVendidas, 4);

        // 3. Caja unificada
        final cajaRep = await reportesRepo.getReporteCaja(
          desde: desde,
          hasta: hasta,
        );
        expect(cajaRep.ventasEfectivo, 30.00);
        expect(cajaRep.ventasQr, 20.00);
        expect(cajaRep.ventasTransferencia, 0.00);
        expect(cajaRep.egresosManuales, 10.00);
        expect(cajaRep.flujoNetoPeriodo, 40.00);

        // 4. Alertas
        final alertas = await reportesRepo.getReporteAlertas(
          referenceDate: today,
        );
        expect(alertas.lotesVencidos.length, 1);
        expect(alertas.lotesPorVencer.length, 1);
        expect(alertas.productosStockBajo.length, 2);

        // 5. Valorización (prodA quedan 2 a compra 5 / venta 8; prodB queda 1 a compra 15 / venta 22)
        // Compra: 2*5 + 1*15 = 25 | Venta: 2*8 + 1*22 = 38 | Potencial = 13
        final valorizacion = await reportesRepo.getReporteValorizacion();
        expect(valorizacion.valorCompraTotal, 25.00);
        expect(valorizacion.valorVentaTotal, 38.00);
        expect(valorizacion.utilidadPotencial, 13.00);

        // 6. Generación real de los 6 PDFs (encabezado binario válido %PDF-)
        final contexto = await reportesRepo.getContexto(
          desde: desde,
          hasta: hasta,
          usuarioGenerador: 'admin',
        );

        final pdfs = await Future.wait([
          pdfService.buildUtilidadesPdf(contexto: contexto, data: utilidades),
          pdfService.buildMasConsumidosPdf(contexto: contexto, items: top),
          pdfService.buildCajaPdf(contexto: contexto, data: cajaRep),
          pdfService.buildAlertasPdf(contexto: contexto, data: alertas),
          pdfService.buildValorizacionPdf(
            contexto: contexto,
            data: valorizacion,
          ),
          pdfService.buildResumenGeneralPdf(
            contexto: contexto,
            utilidades: utilidades,
            topProductos: top,
            caja: cajaRep,
            alertas: alertas,
            valorizacion: valorizacion,
          ),
        ]);

        for (final bytes in pdfs) {
          expect(bytes.length, greaterThan(500));
          final header = ascii.decode(bytes.sublist(0, 5));
          expect(header, '%PDF-');
        }
      },
    );
  });
}
