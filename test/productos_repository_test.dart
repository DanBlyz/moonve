import 'package:flutter_test/flutter_test.dart';
import 'package:moonve/core/database/database_helper.dart';
import 'package:moonve/features/catalogos/data/catalogos_repository.dart';
import 'package:moonve/features/productos/data/productos_repository.dart';

void main() {
  late DatabaseHelper dbHelper;
  late CatalogosRepository catalogosRepo;
  late ProductosRepository productosRepo;

  setUp(() {
    dbHelper = DatabaseHelper.forTest();
    catalogosRepo = CatalogosRepository(dbHelper: dbHelper);
    productosRepo = ProductosRepository(dbHelper: dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  group('ProductosRepository con SQLite real (FFI)', () {
    test('crea, busca por código de barras, edita y elimina lógicamente', () async {
      final marca = await catalogosRepo.createMarcaProveedor(
        actorUserId: 1,
        nombreMarca: 'PIL',
        nombreEmpresa: 'PIL Andina S.A.',
        nombreProveedor: 'Carlos Mamani',
      );
      final cat = await catalogosRepo.createCategoria(
        actorUserId: 1,
        nombre: 'Lácteos',
        colorHex: '#6D28D9',
      );

      final prod = await productosRepo.createProducto(
        actorUserId: 1,
        nombre: 'Leche Entera 1L',
        marcaProveedorId: marca.id,
        categoriaId: cat.id,
        codigoBarras: '7771234567890',
        unidadMedida: 'UNIDAD',
        precioCompra: 5.50,
        precioVenta: 7.00,
        stockMinimo: 10,
      );

      expect(prod.marcaNombre, 'PIL');
      expect(prod.categoriaNombre, 'Lácteos');
      expect(prod.precioCompra, 5.50);
      expect(prod.precioVenta, 7.00);
      expect(prod.gananciaUnitaria, 1.50);
      expect(prod.audit.usuarioCreadorId, 1);

      // Búsqueda exacta por código de barras (escáner).
      final scanned = await productosRepo.findByBarcode('7771234567890');
      expect(scanned?.id, prod.id);

      // Código de barras duplicado en producto activo debe fallar.
      await expectLater(
        productosRepo.createProducto(
          actorUserId: 1,
          nombre: 'Otro producto',
          marcaProveedorId: marca.id,
          codigoBarras: '7771234567890',
          precioCompra: 2,
          precioVenta: 3,
        ),
        throwsA(isA<ProductosException>()),
      );

      // Filtro por categoría y stock bajo.
      final filtrados = await productosRepo.listProductos(
        categoriaId: cat.id,
        soloStockBajo: true,
      );
      expect(filtrados.length, 1);

      // Edición con auditoría.
      final editado = await productosRepo.updateProducto(
        actorUserId: 1,
        id: prod.id,
        nombre: 'Leche Entera PIL 1L',
        marcaProveedorId: marca.id,
        categoriaId: cat.id,
        codigoBarras: '7771234567890',
        precioCompra: 6.00,
        precioVenta: 7.50,
        stockMinimo: 12,
      );
      expect(editado.nombre, 'Leche Entera PIL 1L');
      expect(editado.audit.usuarioModificadorId, 1);

      // Borrado lógico permite reutilizar código de barras y oculta del catálogo.
      await productosRepo.softDeleteProducto(actorUserId: 1, id: prod.id);
      expect(await productosRepo.findByBarcode('7771234567890'), isNull);
      expect(await productosRepo.listProductos(), isEmpty);
    });
  });
}
