import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/catalogos/data/catalogos_repository.dart';
import 'package:moonve/features/inventario/data/inventario_repository.dart';
import 'package:moonve/features/inventario/domain/inventario_models.dart';
import 'package:moonve/features/productos/data/productos_repository.dart';

void main() {
  late DatabaseHelper dbHelper;
  late CatalogosRepository catalogosRepo;
  late ProductosRepository productosRepo;
  late InventarioRepository inventarioRepo;

  setUp(() {
    dbHelper = DatabaseHelper.forTest();
    catalogosRepo = CatalogosRepository(dbHelper: dbHelper);
    productosRepo = ProductosRepository(dbHelper: dbHelper);
    inventarioRepo = InventarioRepository(dbHelper: dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('InventarioRepository con SQLite real (FFI)', () {
    test(
      'registrarIngresoLote actualiza automáticamente precio_compra, precio_venta y stock en productos y crea movimiento',
      () async {
        final marca = await catalogosRepo.createMarcaProveedor(
          actorUserId: 1,
          nombreMarca: 'Coca-Cola',
          nombreEmpresa: 'EMBOL S.A.',
          nombreProveedor: 'Pedro Ruiz',
        );
        final prod = await productosRepo.createProducto(
          actorUserId: 1,
          nombre: 'Coca-Cola 2L',
          marcaProveedorId: marca.id,
          codigoBarras: '7771000200030',
          precioCompra: 8.00,
          precioVenta: 10.00,
        );

        // Ingreso de lote con nuevos precios (9.50 compra, 12.00 venta).
        final lote = await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prod.id,
          fechaCompra: DateTime(2026, 12, 4),
          fechaVencimiento: DateTime(2027, 3, 1),
          precioCompra: 9.50,
          precioVenta: 12.00,
          cantidad: 24,
          observaciones: 'Compra mayorista',
        );

        expect(lote.cantidadDisponible, 24);
        expect(lote.codigoLote, startsWith('LOT-20261204-'));

        // Verificar que productos actualizó precios y stock automáticamente.
        final prodActualizado = await productosRepo.getById(prod.id);
        expect(prodActualizado!.precioCompra, 9.50);
        expect(prodActualizado.precioVenta, 12.00);
        expect(prodActualizado.stockActual, 24);

        // Verificar registro en movimientos (kardex).
        final movs = await inventarioRepo.listMovimientos(productoId: prod.id);
        expect(movs.length, 1);
        expect(movs.first.tipoMovimiento, TiposMovimiento.ingreso);
        expect(movs.first.motivo, MotivosMovimiento.compraLote);
        expect(movs.first.stockAnteriorLote, 0);
        expect(movs.first.stockPosteriorLote, 24);
      },
    );

    test(
      'consumirStockFefoEnTransaccion descuenta primero el lote que vence antes (FEFO) y cruza lotes sin stock negativo',
      () async {
        final marca = await catalogosRepo.createMarcaProveedor(
          actorUserId: 1,
          nombreMarca: 'PIL',
          nombreEmpresa: 'PIL Andina',
          nombreProveedor: 'Ana Flores',
        );
        final prod = await productosRepo.createProducto(
          actorUserId: 1,
          nombre: 'Yogurt 1L',
          marcaProveedorId: marca.id,
          precioCompra: 10.00,
          precioVenta: 14.00,
        );

        // Lote A: ingresado primero pero vence MÁS TARDE (Junio 2027), costo 10.00.
        final loteA = await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prod.id,
          codigoLote: 'LOTE-A-TARDE',
          fechaCompra: DateTime(2026, 12, 1),
          fechaVencimiento: DateTime(2027, 6, 1),
          precioCompra: 10.00,
          precioVenta: 14.00,
          cantidad: 10,
        );

        // Lote B: ingresado después pero vence ANTES (Enero 2027), costo 11.50.
        final loteB = await inventarioRepo.registrarIngresoLote(
          actorUserId: 1,
          productoId: prod.id,
          codigoLote: 'LOTE-B-PRONTO',
          fechaCompra: DateTime(2026, 12, 4),
          fechaVencimiento: DateTime(2027, 1, 15),
          precioCompra: 11.50,
          precioVenta: 15.00,
          cantidad: 4,
        );

        // Consumir 6 unidades por FEFO: debe agotar los 4 de Lote B y tomar 2 de Lote A.
        final db = await dbHelper.database;
        final consumos = await db.transaction((txn) async {
          return inventarioRepo.consumirStockFefoEnTransaccion(
            txn,
            actorUserId: 1,
            productoId: prod.id,
            sucursalId: 1,
            cantidadRequerida: 6,
            precioVentaUnitario: 15.00,
            ventaId: 99,
          );
        });

        expect(consumos.length, 2);
        expect(consumos[0].loteId, loteB.id);
        expect(consumos[0].cantidadConsumida, 4);
        expect(consumos[0].precioCompraUnitario, 11.50);

        expect(consumos[1].loteId, loteA.id);
        expect(consumos[1].cantidadConsumida, 2);
        expect(consumos[1].precioCompraUnitario, 10.00);

        final prodDespues = await productosRepo.getById(prod.id);
        expect(prodDespues!.stockActual, 8);

        // Intentar consumir más de lo disponible (9 > 8) debe fallar y revertir transacción.
        await expectLater(
          db.transaction((txn) async {
            return inventarioRepo.consumirStockFefoEnTransaccion(
              txn,
              actorUserId: 1,
              productoId: prod.id,
              sucursalId: 1,
              cantidadRequerida: 9,
              precioVentaUnitario: 15.00,
              ventaId: 100,
            );
          }),
          throwsA(isA<InventarioException>()),
        );
        expect((await productosRepo.getById(prod.id))!.stockActual, 8);
      },
    );

    test('registrarSalidaManual descuenta lote, actualiza stock y valida saldo', () async {
      final marca = await catalogosRepo.createMarcaProveedor(
        actorUserId: 1,
        nombreMarca: 'Delizia',
        nombreEmpresa: 'Delizia S.R.L.',
        nombreProveedor: 'Luis Castro',
      );
      final prod = await productosRepo.createProducto(
        actorUserId: 1,
        nombre: 'Helado 1L',
        marcaProveedorId: marca.id,
        precioCompra: 15.00,
        precioVenta: 20.00,
      );
      final lote = await inventarioRepo.registrarIngresoLote(
        actorUserId: 1,
        productoId: prod.id,
        fechaCompra: DateTime(2026, 12, 4),
        precioCompra: 15.00,
        precioVenta: 20.00,
        cantidad: 5,
      );

      // No permite retirar más del disponible.
      await expectLater(
        inventarioRepo.registrarSalidaManual(
          actorUserId: 1,
          loteId: lote.id,
          cantidad: 6,
          motivo: MotivosMovimiento.mermaVencimiento,
        ),
        throwsA(isA<InventarioException>()),
      );

      await inventarioRepo.registrarSalidaManual(
        actorUserId: 1,
        loteId: lote.id,
        cantidad: 2,
        motivo: MotivosMovimiento.mermaVencimiento,
        observaciones: 'Envase dañado',
      );

      final prodActual = await productosRepo.getById(prod.id);
      expect(prodActual!.stockActual, 3);

      final salidas = await inventarioRepo.listMovimientos(
        tipoMovimiento: TiposMovimiento.salida,
      );
      expect(salidas.length, 1);
      expect(salidas.first.stockAnteriorLote, 5);
      expect(salidas.first.stockPosteriorLote, 3);
    });
  });
}
