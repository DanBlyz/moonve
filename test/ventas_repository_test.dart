import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/cajas/data/cajas_repository.dart';
import 'package:moonve/features/cajas/domain/caja_models.dart';
import 'package:moonve/features/catalogos/data/catalogos_repository.dart';
import 'package:moonve/features/inventario/data/inventario_repository.dart';
import 'package:moonve/features/productos/data/productos_repository.dart';
import 'package:moonve/features/ventas/data/ventas_repository.dart';
import 'package:moonve/features/ventas/domain/venta_models.dart';

void main() {
  late DatabaseHelper dbHelper;
  late CatalogosRepository catalogosRepo;
  late ProductosRepository productosRepo;
  late InventarioRepository inventarioRepo;
  late CajasRepository cajasRepo;
  late VentasRepository ventasRepo;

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
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('VentasRepository end-to-end con SQLite real (FFI)', () {
    test('exige tener una caja abierta antes de registrar una venta', () async {
      final marca = await catalogosRepo.createMarcaProveedor(
        actorUserId: 1,
        nombreMarca: 'PIL',
        nombreEmpresa: 'PIL Andina',
        nombreProveedor: 'Carlos',
      );
      final prod = await productosRepo.createProducto(
        actorUserId: 1,
        nombre: 'Leche 1L',
        marcaProveedorId: marca.id,
        precioCompra: 5,
        precioVenta: 7,
      );
      await inventarioRepo.registrarIngresoLote(
        actorUserId: 1,
        productoId: prod.id,
        fechaCompra: DateTime(2026, 12, 4),
        precioCompra: 5,
        precioVenta: 7,
        cantidad: 10,
      );

      await expectLater(
        ventasRepo.registrarVenta(
          actorUserId: 1,
          items: [VentaItemInput(productoId: prod.id, cantidad: 2)],
          montoEfectivo: 14,
        ),
        throwsA(isA<VentasException>()),
      );
    });

    test(
      'registra venta con recibo automático, descuento fijo Bs, pago mixto, FEFO multi-lote, movimientos_caja y anulación reversible',
      () async {
        final marca = await catalogosRepo.createMarcaProveedor(
          actorUserId: 1,
          nombreMarca: 'Delizia',
          nombreEmpresa: 'Delizia S.R.L.',
          nombreProveedor: 'Ana',
        );
        final prod = await productosRepo.createProducto(
          actorUserId: 1,
          nombre: 'Jugo 1L',
          marcaProveedorId: marca.id,
          precioCompra: 6.00,
          precioVenta: 10.00,
        );

        // Lote 1: vence más tarde (costo 6.00), 10 unidades.
        final loteTarde = await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prod.id,
          codigoLote: 'LOT-TARDE',
          fechaCompra: DateTime(2026, 12, 1),
          fechaVencimiento: DateTime(2027, 8, 1),
          precioCompra: 6.00,
          precioVenta: 10.00,
          cantidad: 10,
        );

        // Lote 2: vence ANTES (costo 7.00, actualiza precio venta a 12.00 Bs!), 3 unidades.
        final lotePronto = await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prod.id,
          codigoLote: 'LOT-PRONTO',
          fechaCompra: DateTime(2026, 12, 4),
          fechaVencimiento: DateTime(2027, 1, 10),
          precioCompra: 7.00,
          precioVenta: 12.00,
          cantidad: 3,
        );

        // Abrir caja con Bs 100.00 en efectivo.
        final caja = await cajasRepo.abrirCaja(
          actorUserId: 1,
          montoAperturaEfectivo: 100.00,
        );

        // Vender 5 unidades a Bs 12.00 (subtotal = 60.00), descuento fijo = 5.00 -> total = 55.00 Bs.
        // Pago mixto: 30.00 Efectivo (recibe 50.00 -> cambio 20.00) + 15.00 QR + 10.00 Transferencia.
        final completa = await ventasRepo.registrarVenta(
          actorUserId: 1,
          items: [VentaItemInput(productoId: prod.id, cantidad: 5)],
          descuentoGlobal: 5.00,
          montoEfectivo: 30.00,
          montoQr: 15.00,
          montoTransferencia: 10.00,
          montoRecibidoEfectivo: 50.00,
        );

        expect(completa.venta.numeroRecibo, 'REC-000001');
        expect(completa.venta.subtotal, 60.00);
        expect(completa.venta.descuentoGlobal, 5.00);
        expect(completa.venta.total, 55.00);
        expect(completa.venta.metodoPago, MetodosPago.mixto);
        expect(completa.venta.cambioVuelto, 20.00);

        // FEFO: 3 unidades de LOT-PRONTO (costo 7) + 2 unidades de LOT-TARDE (costo 6).
        // Costo total = 3*7 + 2*6 = 21 + 12 = 33.00 -> Utilidad neta = 55 - 33 = 22.00 Bs.
        expect(completa.detalles.length, 2);
        expect(completa.detalles[0].loteId, lotePronto.id);
        expect(completa.detalles[0].cantidad, 3);
        expect(completa.detalles[0].precioCompraUnitario, 7.00);
        expect(completa.detalles[1].loteId, loteTarde.id);
        expect(completa.detalles[1].cantidad, 2);
        expect(completa.detalles[1].precioCompraUnitario, 6.00);
        expect(completa.utilidadNeta, 22.00);

        // Stock restante del producto: 13 - 5 = 8.
        expect((await productosRepo.getById(prod.id))!.stockActual, 8);

        // Libro unificado `movimientos_caja` debe tener 3 filas vinculadas a venta_id.
        expect(completa.pagosCaja.length, 3);
        expect(
          completa.pagosCaja.every((m) => m.ventaId == completa.venta.id),
          isTrue,
        );

        // Verificar totales actualizados en caja:
        final cajaActual = await cajasRepo.getCajaById(caja.id);
        expect(cajaActual!.totalEfectivo, 30.00);
        expect(cajaActual.totalQr, 15.00);
        expect(cajaActual.totalTransferencia, 10.00);
        expect(cajaActual.montoCierreEfectivoEsperado, 130.00);
        expect(cajaActual.montoCierreTotalEsperado, 155.00);

        // Anular la venta: debe devolver el stock a los 2 lotes y revertir los 3 pagos en caja.
        final anulada = await ventasRepo.anularVenta(
          actorUserId: 1,
          ventaId: completa.venta.id,
          motivo: 'Error de digitación',
        );
        expect(anulada.venta.estaAnulada, isTrue);
        expect((await productosRepo.getById(prod.id))!.stockActual, 13);

        final cajaTrasAnular = await cajasRepo.getCajaById(caja.id);
        expect(cajaTrasAnular!.totalEfectivo, 0.00);
        expect(cajaTrasAnular.totalQr, 0.00);
        expect(cajaTrasAnular.totalTransferencia, 0.00);
        expect(cajaTrasAnular.montoCierreEfectivoEsperado, 100.00);
        expect(cajaTrasAnular.montoCierreTotalEsperado, 100.00);
      },
    );
  });
}
