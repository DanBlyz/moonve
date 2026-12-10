import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/catalogos/data/catalogos_repository.dart';

void main() {
  late DatabaseHelper dbHelper;
  late CatalogosRepository repo;

  setUp(() {
    dbHelper = DatabaseHelper.forTest();
    repo = CatalogosRepository(dbHelper: dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('CatalogosRepository con SQLite real (FFI)', () {
    test('gestiona Sucursales y protege la sucursal activa contra borrado', () async {
      final inicial = await repo.listSucursales();
      expect(inicial.length, 1);
      expect(inicial.first.id, 1);

      // Solo id = 1 puede gestionar sucursales.
      await expectLater(
        repo.createSucursal(
          actorUserId: 2,
          nombre: 'No autorizada',
          direccion: 'Sin permiso',
        ),
        throwsA(isA<CatalogosException>()),
      );

      // No se puede eliminar la sucursal activa (id = 1).
      await expectLater(
        repo.softDeleteSucursal(actorUserId: 1, id: 1),
        throwsA(isA<CatalogosException>()),
      );

      final creada = await repo.createSucursal(
        actorUserId: 1,
        nombre: 'Sucursal Norte',
        direccion: 'Av. Blanco Galindo Km 4',
        telefono: '4422110',
        nit: '1234567019',
      );
      expect(creada.audit.usuarioCreadorId, 1);

      final editada = await repo.updateSucursal(
        actorUserId: 1,
        id: creada.id,
        nombre: 'Sucursal Norte Renovada',
        direccion: 'Av. Blanco Galindo Km 5',
      );
      expect(editada.nombre, 'Sucursal Norte Renovada');
      expect(editada.audit.usuarioModificadorId, 1);

      await repo.softDeleteSucursal(actorUserId: 1, id: creada.id);
      final activas = await repo.listSucursales();
      expect(activas.length, 1);
    });

    test('gestiona Clientes y protege Consumidor Final (id = 1)', () async {
      await expectLater(
        repo.softDeleteCliente(actorUserId: 1, id: 1),
        throwsA(isA<CatalogosException>()),
      );

      final cliente = await repo.createCliente(
        actorUserId: 1,
        nombres: 'Juan',
        apellidoPaterno: 'Pérez',
        apellidoMaterno: 'Torrez',
        cedulaONit: '5544332',
        celular: '71234567',
      );
      expect(cliente.nombreCompleto, 'Juan Pérez Torrez');

      final encontrados = await repo.listClientes(query: '5544332');
      expect(encontrados.length, 1);
      expect(encontrados.first.id, cliente.id);

      await repo.softDeleteCliente(actorUserId: 1, id: cliente.id);
      final trasBorrar = await repo.listClientes(query: '5544332');
      expect(trasBorrar, isEmpty);
    });

    test('gestiona Marcas - Proveedores con búsqueda y borrado lógico', () async {
      final marca = await repo.createMarcaProveedor(
        actorUserId: 1,
        nombreMarca: 'PIL',
        nombreEmpresa: 'PIL Andina S.A.',
        nombreProveedor: 'Carlos Mamani',
        celular: '76543210',
        nit: '1020757027',
      );
      expect(marca.etiquetaCompleta, 'PIL — PIL Andina S.A.');

      final filtrados = await repo.listMarcasProveedores(query: 'Andina');
      expect(filtrados.length, 1);

      await repo.softDeleteMarcaProveedor(actorUserId: 1, id: marca.id);
      expect(await repo.listMarcasProveedores(), isEmpty);
    });

    test('gestiona Categorías incluyendo reactivación de borrado lógico', () async {
      final cat = await repo.createCategoria(
        actorUserId: 1,
        nombre: 'Bebidas',
        descripcion: 'Gaseosas, jugos y aguas',
        colorHex: '#6D28D9',
      );
      expect(cat.nombre, 'Bebidas');

      // Duplicado activo debe fallar.
      await expectLater(
        repo.createCategoria(actorUserId: 1, nombre: 'bebidas'),
        throwsA(isA<CatalogosException>()),
      );

      await repo.softDeleteCategoria(actorUserId: 1, id: cat.id);
      expect(await repo.listCategorias(), isEmpty);

      // Recrear el mismo nombre reactiva limpiamente sin violar UNIQUE.
      final reactivada = await repo.createCategoria(
        actorUserId: 1,
        nombre: 'Bebidas',
        colorHex: '#0D9488',
      );
      expect(reactivada.id, cat.id);
      expect(reactivada.colorHex, '#0D9488');
    });

    test('actualiza Configuración de Tienda con auditoría', () async {
      final s2 = await repo.createSucursal(
        actorUserId: 1,
        nombre: 'Sucursal Sur',
        direccion: 'Av. Petrolera',
      );

      final updated = await repo.updateConfiguracion(
        actorUserId: 1,
        sucursalActivaId: s2.id,
        prefijoRecibo: 'MNV-',
        diasAlertaVencimiento: 15,
      );

      expect(updated.sucursalActivaId, s2.id);
      expect(updated.prefijoRecibo, 'MNV-');
      expect(updated.diasAlertaVencimiento, 15);
      expect(updated.monedaSimbolo, 'Bs');
      expect(updated.estrategiaLotes, 'FEFO');
      expect(updated.audit.usuarioModificadorId, 1);
    });
  });
}
