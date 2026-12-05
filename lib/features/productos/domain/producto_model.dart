import '../../../core/models/audit_fields.dart';

/// Unidades de medida comunes en tienda de zona.
const List<String> unidadesMedidaComunes = [
  'UNIDAD',
  'PAQUETE',
  'CAJA',
  'KG',
  'LITRO',
  'DOCENA',
  'SOBRE',
  'BOTELLA',
];

/// Modelo de dominio para la entidad `productos` con datos enriquecidos
/// de `marcas_proveedores` y `categorias`.
class ProductoModel {
  const ProductoModel({
    required this.id,
    this.codigoBarras,
    required this.nombre,
    this.descripcion,
    required this.marcaProveedorId,
    this.categoriaId,
    required this.unidadMedida,
    required this.precioCompra,
    required this.precioVenta,
    required this.stockActual,
    required this.stockMinimo,
    this.imagenPath,
    required this.audit,
    this.marcaNombre,
    this.empresaNombre,
    this.categoriaNombre,
    this.categoriaColorHex,
  });

  final int id;
  final String? codigoBarras;
  final String nombre;
  final String? descripcion;
  final int marcaProveedorId;
  final int? categoriaId;
  final String unidadMedida;
  final double precioCompra;
  final double precioVenta;
  final double stockActual;
  final double stockMinimo;
  final String? imagenPath;
  final AuditFields audit;

  // Campos resueltos por JOIN para UI
  final String? marcaNombre;
  final String? empresaNombre;
  final String? categoriaNombre;
  final String? categoriaColorHex;

  bool get isSinStock => stockActual <= 0;
  bool get isStockBajo => stockActual > 0 && stockActual <= stockMinimo;
  double get gananciaUnitaria => precioVenta - precioCompra;
  double get margenPorcentaje =>
      precioVenta > 0 ? ((precioVenta - precioCompra) / precioVenta) * 100 : 0;

  factory ProductoModel.fromMap(Map<String, Object?> map) {
    return ProductoModel(
      id: map['id'] as int,
      codigoBarras: map['codigo_barras'] as String?,
      nombre: map['nombre'] as String,
      descripcion: map['descripcion'] as String?,
      marcaProveedorId: map['marca_proveedor_id'] as int,
      categoriaId: map['categoria_id'] as int?,
      unidadMedida: map['unidad_medida'] as String? ?? 'UNIDAD',
      precioCompra: (map['precio_compra'] as num?)?.toDouble() ?? 0,
      precioVenta: (map['precio_venta'] as num?)?.toDouble() ?? 0,
      stockActual: (map['stock_actual'] as num?)?.toDouble() ?? 0,
      stockMinimo: (map['stock_minimo'] as num?)?.toDouble() ?? 0,
      imagenPath: map['imagen_path'] as String?,
      audit: AuditFields.fromMap(map),
      marcaNombre: map['marca_nombre'] as String?,
      empresaNombre: map['empresa_nombre'] as String?,
      categoriaNombre: map['categoria_nombre'] as String?,
      categoriaColorHex: map['categoria_color_hex'] as String?,
    );
  }
}

/// Resumen ligero de un lote activo para mostrar en el detalle del producto (orden FEFO).
class LoteProductoResumen {
  const LoteProductoResumen({
    required this.id,
    required this.codigoLote,
    required this.fechaCompra,
    this.fechaVencimiento,
    required this.precioCompra,
    required this.precioVenta,
    required this.cantidadInicial,
    required this.cantidadDisponible,
  });

  final int id;
  final String codigoLote;
  final DateTime fechaCompra;
  final DateTime? fechaVencimiento;
  final double precioCompra;
  final double precioVenta;
  final double cantidadInicial;
  final double cantidadDisponible;

  factory LoteProductoResumen.fromMap(Map<String, Object?> map) {
    return LoteProductoResumen(
      id: map['id'] as int,
      codigoLote: map['codigo_lote'] as String,
      fechaCompra: DateTime.parse(map['fecha_compra'] as String),
      fechaVencimiento: map['fecha_vencimiento'] != null
          ? DateTime.parse(map['fecha_vencimiento'] as String)
          : null,
      precioCompra: (map['precio_compra'] as num).toDouble(),
      precioVenta: (map['precio_venta'] as num).toDouble(),
      cantidadInicial: (map['cantidad_inicial'] as num).toDouble(),
      cantidadDisponible: (map['cantidad_disponible'] as num).toDouble(),
    );
  }
}
