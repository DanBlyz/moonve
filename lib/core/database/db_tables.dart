/// Constantes de nombres de tablas y columnas de auditoría de SQLite.
///
/// Alineado con `docs/02_Arquitectura/Modelo_de_Datos.md`.
abstract final class DbTables {
  static const String usuarios = 'usuarios';
  static const String sucursales = 'sucursales';
  static const String clientes = 'clientes';
  static const String marcasProveedores = 'marcas_proveedores';
  static const String categorias = 'categorias';
  static const String productos = 'productos';
  static const String lotes = 'lotes';
  static const String movimientos = 'movimientos';
  static const String cajas = 'cajas';
  static const String movimientosCaja = 'movimientos_caja';
  static const String ventas = 'ventas';
  static const String detalleVentas = 'detalle_ventas';
  static const String configuracionApp = 'configuracion_app';
}

/// Columnas obligatorias de auditoría universal presentes en las 13 tablas.
abstract final class AuditCols {
  static const String usuarioCreadorId = 'usuario_creador_id';
  static const String fechaCreacion = 'fecha_creacion';
  static const String usuarioModificadorId = 'usuario_modificador_id';
  static const String fechaModificacion = 'fecha_modificacion';
  static const String usuarioEliminadorId = 'usuario_eliminador_id';
  static const String fechaEliminacion = 'fecha_eliminacion';
  static const String activo = 'activo';

  /// Fragmento DDL reutilizable en todas las tablas.
  static const String ddlColumns = '''
    usuario_creador_id INTEGER NOT NULL,
    fecha_creacion TEXT NOT NULL,
    usuario_modificador_id INTEGER,
    fecha_modificacion TEXT,
    usuario_eliminador_id INTEGER,
    fecha_eliminacion TEXT,
    activo INTEGER NOT NULL DEFAULT 1,
    FOREIGN KEY (usuario_creador_id) REFERENCES usuarios(id),
    FOREIGN KEY (usuario_modificador_id) REFERENCES usuarios(id),
    FOREIGN KEY (usuario_eliminador_id) REFERENCES usuarios(id)
  ''';
}
