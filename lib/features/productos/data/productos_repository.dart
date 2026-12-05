import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/models/audit_fields.dart';
import '../../../core/utils/formatters.dart';
import '../domain/producto_model.dart';

/// Excepción controlada para reglas de negocio del módulo de Productos.
class ProductosException implements Exception {
  const ProductosException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repositorio SQLite del Módulo 01 — Productos.
class ProductosRepository {
  ProductosRepository({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  static const String _baseSelect = '''
    SELECT
      p.*,
      mp.nombre_marca AS marca_nombre,
      mp.nombre_empresa AS empresa_nombre,
      c.nombre AS categoria_nombre,
      c.color_hex AS categoria_color_hex
    FROM ${DbTables.productos} p
    LEFT JOIN ${DbTables.marcasProveedores} mp ON mp.id = p.marca_proveedor_id
    LEFT JOIN ${DbTables.categorias} c ON c.id = p.categoria_id
  ''';

  /// Lista productos activos con búsqueda por nombre/código/marca y filtros opcionales.
  Future<List<ProductoModel>> listProductos({
    String? query,
    int? categoriaId,
    int? marcaProveedorId,
    bool soloStockBajo = false,
  }) async {
    final db = await _db;
    final whereParts = <String>['p.${AuditCols.activo} = 1'];
    final args = <Object?>[];

    final trimmed = query?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      final like = '%${trimmed.toLowerCase()}%';
      whereParts.add(
        '(LOWER(p.nombre) LIKE ? OR '
        "LOWER(COALESCE(p.codigo_barras, '')) LIKE ? OR "
        "LOWER(COALESCE(p.descripcion, '')) LIKE ? OR "
        "LOWER(COALESCE(mp.nombre_marca, '')) LIKE ?)",
      );
      args.addAll([like, like, like, like]);
    }

    if (categoriaId != null) {
      whereParts.add('p.categoria_id = ?');
      args.add(categoriaId);
    }

    if (marcaProveedorId != null) {
      whereParts.add('p.marca_proveedor_id = ?');
      args.add(marcaProveedorId);
    }

    if (soloStockBajo) {
      whereParts.add('p.stock_actual <= p.stock_minimo');
    }

    final sql =
        '$_baseSelect WHERE ${whereParts.join(' AND ')} ORDER BY p.nombre ASC';
    final rows = await db.rawQuery(sql, args);
    return rows.map(ProductoModel.fromMap).toList();
  }

  /// Obtiene un producto activo por ID.
  Future<ProductoModel?> getById(int id) async {
    final db = await _db;
    final rows = await db.rawQuery(
      '$_baseSelect WHERE p.id = ? AND p.${AuditCols.activo} = 1 LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return null;
    return ProductoModel.fromMap(rows.first);
  }

  /// Busca un producto activo por código de barras exacto (para escáner en Productos, Lotes y Ventas).
  Future<ProductoModel?> findByBarcode(String barcode) async {
    final clean = barcode.trim();
    if (clean.isEmpty) return null;
    final db = await _db;
    final rows = await db.rawQuery(
      '$_baseSelect '
      'WHERE LOWER(p.codigo_barras) = ? AND p.${AuditCols.activo} = 1 '
      'LIMIT 1',
      [clean.toLowerCase()],
    );
    if (rows.isEmpty) return null;
    return ProductoModel.fromMap(rows.first);
  }

  /// Lista los lotes activos con saldo disponible de un producto en orden FEFO.
  Future<List<LoteProductoResumen>> listActiveLotesFefo(int productoId) async {
    final db = await _db;
    final rows = await db.query(
      DbTables.lotes,
      columns: [
        'id',
        'codigo_lote',
        'fecha_compra',
        'fecha_vencimiento',
        'precio_compra',
        'precio_venta',
        'cantidad_inicial',
        'cantidad_disponible',
      ],
      where:
          'producto_id = ? AND ${AuditCols.activo} = 1 AND cantidad_disponible > 0',
      whereArgs: [productoId],
      orderBy:
          'CASE WHEN fecha_vencimiento IS NULL THEN 1 ELSE 0 END ASC, '
          'fecha_vencimiento ASC, fecha_compra ASC, id ASC',
    );
    return rows.map(LoteProductoResumen.fromMap).toList();
  }

  /// Crea un nuevo producto con validación de código de barras único y auditoría.
  Future<ProductoModel> createProducto({
    required int actorUserId,
    required String nombre,
    required int marcaProveedorId,
    int? categoriaId,
    String? codigoBarras,
    String? descripcion,
    String unidadMedida = 'UNIDAD',
    required double precioCompra,
    required double precioVenta,
    double stockMinimo = 0,
  }) async {
    final cleanNombre = nombre.trim();
    if (cleanNombre.isEmpty) {
      throw const ProductosException('El nombre del producto es obligatorio.');
    }
    if (precioCompra < 0 || precioVenta < 0 || stockMinimo < 0) {
      throw const ProductosException(
        'Los precios y el stock mínimo no pueden ser negativos.',
      );
    }

    final cleanBarcode = _nullIfBlank(codigoBarras);
    final db = await _db;

    if (cleanBarcode != null) {
      await _ensureUniqueBarcode(db, barcode: cleanBarcode);
    }

    final id = await db.insert(DbTables.productos, {
      'codigo_barras': cleanBarcode,
      'nombre': cleanNombre,
      'descripcion': _nullIfBlank(descripcion),
      'marca_proveedor_id': marcaProveedorId,
      'categoria_id': categoriaId,
      'unidad_medida': unidadMedida.trim().isEmpty
          ? 'UNIDAD'
          : unidadMedida.trim().toUpperCase(),
      'precio_compra': MoonveFormatters.roundMoney(precioCompra),
      'precio_venta': MoonveFormatters.roundMoney(precioVenta),
      'stock_actual': 0,
      'stock_minimo': stockMinimo,
      ...AuditFields.createMap(actorUserId),
    });

    final created = await getById(id);
    if (created == null) {
      throw const ProductosException('No se pudo recuperar el producto creado.');
    }
    return created;
  }

  /// Modifica un producto existente registrando `usuario_modificador_id`.
  Future<ProductoModel> updateProducto({
    required int actorUserId,
    required int id,
    required String nombre,
    required int marcaProveedorId,
    int? categoriaId,
    String? codigoBarras,
    String? descripcion,
    String unidadMedida = 'UNIDAD',
    required double precioCompra,
    required double precioVenta,
    double stockMinimo = 0,
  }) async {
    final cleanNombre = nombre.trim();
    if (cleanNombre.isEmpty) {
      throw const ProductosException('El nombre del producto es obligatorio.');
    }
    if (precioCompra < 0 || precioVenta < 0 || stockMinimo < 0) {
      throw const ProductosException(
        'Los precios y el stock mínimo no pueden ser negativos.',
      );
    }

    final cleanBarcode = _nullIfBlank(codigoBarras);
    final db = await _db;

    if (cleanBarcode != null) {
      await _ensureUniqueBarcode(db, barcode: cleanBarcode, excludeId: id);
    }

    await db.update(
      DbTables.productos,
      {
        'codigo_barras': cleanBarcode,
        'nombre': cleanNombre,
        'descripcion': _nullIfBlank(descripcion),
        'marca_proveedor_id': marcaProveedorId,
        'categoria_id': categoriaId,
        'unidad_medida': unidadMedida.trim().isEmpty
            ? 'UNIDAD'
            : unidadMedida.trim().toUpperCase(),
        'precio_compra': MoonveFormatters.roundMoney(precioCompra),
        'precio_venta': MoonveFormatters.roundMoney(precioVenta),
        'stock_minimo': stockMinimo,
        ...AuditFields.updateMap(actorUserId),
      },
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );

    final updated = await getById(id);
    if (updated == null) {
      throw const ProductosException('Producto no encontrado.');
    }
    return updated;
  }

  /// Borrado lógico del producto registrando `usuario_eliminador_id`.
  Future<void> softDeleteProducto({
    required int actorUserId,
    required int id,
  }) async {
    final db = await _db;
    await db.update(
      DbTables.productos,
      AuditFields.softDeleteMap(actorUserId),
      where: 'id = ? AND ${AuditCols.activo} = 1',
      whereArgs: [id],
    );
  }

  Future<void> _ensureUniqueBarcode(
    Database db, {
    required String barcode,
    int? excludeId,
  }) async {
    final excludeClause = excludeId != null ? ' AND id != ?' : '';
    final args = <Object?>[
      barcode.toLowerCase(),
      ?excludeId,
    ];
    final rows = await db.query(
      DbTables.productos,
      columns: ['id', 'nombre'],
      where:
          'LOWER(codigo_barras) = ? AND ${AuditCols.activo} = 1$excludeClause',
      whereArgs: args,
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final nombreExistente = rows.first['nombre'] as String;
      throw ProductosException(
        'El código de barras ya pertenece al producto "$nombreExistente".',
      );
    }
  }

  String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
