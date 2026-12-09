import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/core/database/db_tables.dart';
import 'package:moonve/core/services/migracion_service.dart';
import 'package:moonve/features/auth/data/auth_repository.dart';
import 'package:moonve/features/cajas/data/cajas_repository.dart';
import 'package:moonve/features/catalogos/data/catalogos_repository.dart';
import 'package:moonve/features/inventario/data/inventario_repository.dart';
import 'package:moonve/features/productos/data/productos_repository.dart';
import 'package:moonve/features/ventas/data/ventas_repository.dart';
import 'package:moonve/features/ventas/domain/venta_models.dart';

void main() {
  group('MigracionService con SQLite real (FFI)', () {
    test(
      'migra las 13 tablas de un dispositivo A a un dispositivo B y preserva secuencias',
      () async {
        // --- DISPOSITIVO A (origen) ---
        final dbA = DatabaseHelper.forTest();
        final authA = AuthRepository(dbHelper: dbA);
        final catA = CatalogosRepository(dbHelper: dbA);
        final prodA = ProductosRepository(dbHelper: dbA);
        final invA = InventarioRepository(dbHelper: dbA);
        final cajaA = CajasRepository(dbHelper: dbA);
        final ventaA = VentasRepository(
          dbHelper: dbA,
          inventarioRepo: invA,
          cajasRepo: cajaA,
        );
        final migA = MigracionService(dbHelper: dbA);

        await authA.createUser(
          actorUserId: 1,
          nombres: 'Sofía',
          apellidoPaterno: 'Mendoza',
          cedula: '8877665',
          nombreUsuario: 'sofia',
          password: 'sofia123',
          sucursalId: 1,
        );
        final marca = await catA.createMarcaProveedor(
          actorUserId: 1,
          nombreMarca: 'PIL',
          nombreEmpresa: 'PIL Andina',
          nombreProveedor: 'Carlos',
        );
        final prod = await prodA.createProducto(
          actorUserId: 1,
          nombre: 'Leche 1L',
          marcaProveedorId: marca.id,
          codigoBarras: '7770001112223',
          precioCompra: 5.5,
          precioVenta: 7.5,
        );
        await invA.registrarIngresoLote(
          actorUserId: 1,
          productoId: prod.id,
          fechaCompra: DateTime(2026, 12, 9),
          precioCompra: 5.5,
          precioVenta: 7.5,
          cantidad: 12,
        );
        await cajaA.abrirCaja(actorUserId: 1, montoAperturaEfectivo: 50);
        await ventaA.registrarVenta(
          actorUserId: 1,
          items: [VentaItemInput(productoId: prod.id, cantidad: 2)],
          montoEfectivo: 10,
          montoQr: 5,
        );

        final exported = await migA.generarBackupBytes(
          exportedByUsername: 'admin',
          now: DateTime(2026, 12, 9, 16, 40),
        );
        expect(exported.resumen.fileName, 'moonve_migracion_20261209_1640.json');
        expect(exported.resumen.conteosPorTabla[DbTables.usuarios], 2);
        expect(exported.resumen.conteosPorTabla[DbTables.ventas], 1);
        expect(exported.resumen.conteosPorTabla[DbTables.movimientosCaja], 2);
        await dbA.close();

        // --- DISPOSITIVO B (destino nuevo) ---
        final dbB = DatabaseHelper.forTest();
        final migB = MigracionService(dbHelper: dbB);
        final authB = AuthRepository(dbHelper: dbB);
        final prodB = ProductosRepository(dbHelper: dbB);
        final ventaB = VentasRepository(dbHelper: dbB);

        final imported = await migB.importarDesdeBytes(
          bytes: exported.bytes,
          fileName: exported.resumen.fileName,
        );
        expect(imported.conteosPorTabla[DbTables.productos], 1);
        expect(imported.conteosPorTabla[DbTables.ventas], 1);

        // El usuario creado en A puede iniciar sesión en B.
        final sofia = await authB.loginWithCredentials(
          username: 'sofia',
          password: 'sofia123',
        );
        expect(sofia, isNotNull);
        expect(sofia!.id, 2);

        // El producto y stock migrados coinciden exactamente (12 - 2 = 10).
        final prodMigrado = await prodB.findByBarcode('7770001112223');
        expect(prodMigrado, isNotNull);
        expect(prodMigrado!.stockActual, 10);

        // Las ventas migradas conservan su recibo y pagos mixtos.
        final ventasMigradas = await ventaB.listVentas();
        expect(ventasMigradas.length, 1);
        expect(ventasMigradas.first.numeroRecibo, 'REC-000001');

        // Crear un nuevo producto en B genera ID = 2 sin colisionar.
        final nuevoProd = await prodB.createProducto(
          actorUserId: 1,
          nombre: 'Pan Molde',
          marcaProveedorId: marca.id,
          precioCompra: 8,
          precioVenta: 11,
        );
        expect(nuevoProd.id, 2);

        await dbB.close();
      },
    );

    test(
      'rechaza archivos inválidos y hace rollback si hay claves foráneas rotas',
      () async {
        final db = DatabaseHelper.forTest();
        final service = MigracionService(dbHelper: db);

        // 1. Archivo que no es JSON.
        await expectLater(
          service.importarDesdeBytes(
            bytes: Uint8List.fromList(utf8.encode('no es json')),
          ),
          throwsA(isA<MigracionException>()),
        );

        // 2. JSON de otra app.
        await expectLater(
          service.importarDesdeBytes(
            bytes: Uint8List.fromList(utf8.encode('{"app":"otra_app"}')),
          ),
          throwsA(isA<MigracionException>()),
        );

        // 3. Archivo con FK rota debe hacer rollback dejando intacta la BD actual.
        final validExport = await service.generarBackupBytes(
          exportedByUsername: 'admin',
        );
        final brokenMap =
            jsonDecode(utf8.decode(validExport.bytes)) as Map<String, dynamic>;
        final tables = brokenMap['tables'] as Map<String, dynamic>;
        (tables[DbTables.productos] as List).add({
          'id': 99,
          'nombre': 'Producto huérfano',
          'marca_proveedor_id': 9999, // FK inexistente
          'unidad_medida': 'UNIDAD',
          'precio_compra': 1.0,
          'precio_venta': 2.0,
          'stock_actual': 0.0,
          'stock_minimo': 0.0,
          'usuario_creador_id': 1,
          'fecha_creacion': DateTime(2026, 12, 9).toIso8601String(),
          'activo': 1,
        });

        await expectLater(
          service.importarDesdeBytes(
            bytes: Uint8List.fromList(utf8.encode(jsonEncode(brokenMap))),
          ),
          throwsA(isA<MigracionException>()),
        );

        // Verificar que la BD original sigue íntegra con su usuario admin.
        final auth = AuthRepository(dbHelper: db);
        final admin = await auth.loginWithCredentials(
          username: DatabaseHelper.defaultAdminUsername,
          password: DatabaseHelper.defaultAdminPassword,
        );
        expect(admin?.id, 1);

        await db.close();
      },
    );
  });
}
