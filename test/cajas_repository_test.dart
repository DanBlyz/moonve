import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/cajas/data/cajas_repository.dart';
import 'package:moonve/features/cajas/domain/caja_models.dart';

void main() {
  late DatabaseHelper dbHelper;
  late CajasRepository repo;

  setUp(() {
    dbHelper = DatabaseHelper.forTest();
    repo = CajasRepository(dbHelper: dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('CajasRepository con SQLite real (FFI)', () {
    test('impide abrir dos cajas simultáneas en la misma sucursal', () async {
      final caja = await repo.abrirCaja(
        actorUserId: 1,
        montoAperturaEfectivo: 200.00,
        observaciones: 'Turno mañana',
      );
      expect(caja.estaAbierta, isTrue);
      expect(caja.montoCierreEfectivoEsperado, 200.00);
      expect(caja.montoCierreTotalEsperado, 200.00);

      await expectLater(
        repo.abrirCaja(actorUserId: 1, montoAperturaEfectivo: 100.00),
        throwsA(isA<CajasException>()),
      );
    });

    test(
      'calcula exactamente Efectivo, QR, Transferencia, movimientos manuales y arqueo al cierre',
      () async {
        final caja = await repo.abrirCaja(
          actorUserId: 1,
          montoAperturaEfectivo: 100.00,
        );

        // Simular pagos de ventas (Efectivo + QR + Transferencia) vía libro unificado.
        final db = await dbHelper.database;
        await db.transaction((txn) async {
          await repo.registrarMovimientoCajaEnTransaccion(
            txn,
            actorUserId: 1,
            cajaId: caja.id,
            tipo: TiposMovimientoCaja.ingreso,
            origen: OrigenesMovimientoCaja.venta,
            metodoPago: MetodosPago.efectivo,
            monto: 50.00,
            descripcion: 'Cobro venta prueba (Efectivo)',
          );
          await repo.registrarMovimientoCajaEnTransaccion(
            txn,
            actorUserId: 1,
            cajaId: caja.id,
            tipo: TiposMovimientoCaja.ingreso,
            origen: OrigenesMovimientoCaja.venta,
            metodoPago: MetodosPago.qr,
            monto: 35.50,
            descripcion: 'Cobro venta prueba (QR)',
          );
          await repo.registrarMovimientoCajaEnTransaccion(
            txn,
            actorUserId: 1,
            cajaId: caja.id,
            tipo: TiposMovimientoCaja.ingreso,
            origen: OrigenesMovimientoCaja.venta,
            metodoPago: MetodosPago.transferencia,
            monto: 80.00,
            descripcion: 'Cobro venta prueba (Transferencia)',
          );
          await repo.recalcularTotalesCajaEnTransaccion(
            txn,
            cajaId: caja.id,
            actorUserId: 1,
          );
        });

        // Registrar un gasto manual en efectivo de 15.00 Bs y un ingreso manual de 20.00 Bs.
        await repo.registrarMovimientoManual(
          actorUserId: 1,
          cajaId: caja.id,
          tipo: TiposMovimientoCaja.egreso,
          metodoPago: MetodosPago.efectivo,
          monto: 15.00,
          descripcion: 'Compra de bolsas',
        );
        final actualizada = await repo.registrarMovimientoManual(
          actorUserId: 1,
          cajaId: caja.id,
          tipo: TiposMovimientoCaja.ingreso,
          metodoPago: MetodosPago.efectivo,
          monto: 20.00,
          descripcion: 'Aporte sencillo',
        );

        // Verificación de acumulados:
        // Apertura: 100 | Ventas Efec: 50 | QR: 35.50 | Transf: 80
        // Ingreso manual Efec: +20 | Egreso manual Efec: -15
        // Efectivo esperado: 100 + 50 + 20 - 15 = 155.00
        // Cierre total esperado: 100 + 50 + 35.50 + 80 + 20 - 15 = 270.50
        expect(actualizada.totalEfectivo, 50.00);
        expect(actualizada.totalQr, 35.50);
        expect(actualizada.totalTransferencia, 80.00);
        expect(actualizada.totalIngresosManuales, 20.00);
        expect(actualizada.totalEgresosManuales, 15.00);
        expect(actualizada.montoCierreEfectivoEsperado, 155.00);
        expect(actualizada.montoCierreTotalEsperado, 270.50);

        final movs = await repo.listMovimientosCaja(cajaId: caja.id);
        expect(movs.length, 5);

        // Cerrar caja con 150.00 físicos -> faltante de -5.00 Bs.
        final cerrada = await repo.cerrarCaja(
          actorUserId: 1,
          cajaId: caja.id,
          montoCierreRealEfectivo: 150.00,
          observaciones: 'Faltante menor por revisar',
        );

        expect(cerrada.estaAbierta, isFalse);
        expect(cerrada.montoCierreRealEfectivo, 150.00);
        expect(cerrada.diferenciaEfectivo, -5.00);
        expect(cerrada.usuarioCierreId, 1);

        // Ya no debe existir caja abierta y aparece en el historial.
        expect(await repo.getCajaAbierta(), isNull);
        final historial = await repo.listHistorialCajas();
        expect(historial.length, 1);
        expect(historial.first.id, caja.id);

        // No permite agregar movimientos a una caja cerrada.
        await expectLater(
          repo.registrarMovimientoManual(
            actorUserId: 1,
            cajaId: caja.id,
            tipo: TiposMovimientoCaja.ingreso,
            metodoPago: MetodosPago.efectivo,
            monto: 10,
            descripcion: 'No permitido',
          ),
          throwsA(isA<CajasException>()),
        );
      },
    );
  });
}
