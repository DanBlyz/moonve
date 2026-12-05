import '../../../core/models/audit_fields.dart';

/// Modelo de dominio para `sucursales`.
class SucursalModel {
  const SucursalModel({
    required this.id,
    required this.nombre,
    required this.direccion,
    this.telefono,
    this.nit,
    required this.audit,
  });

  final int id;
  final String nombre;
  final String direccion;
  final String? telefono;
  final String? nit;
  final AuditFields audit;

  factory SucursalModel.fromMap(Map<String, Object?> map) {
    return SucursalModel(
      id: map['id'] as int,
      nombre: map['nombre'] as String,
      direccion: map['direccion'] as String,
      telefono: map['telefono'] as String?,
      nit: map['nit'] as String?,
      audit: AuditFields.fromMap(map),
    );
  }
}

/// Modelo de dominio para `clientes`.
class ClienteModel {
  const ClienteModel({
    required this.id,
    required this.nombres,
    this.apellidoPaterno,
    this.apellidoMaterno,
    this.cedulaONit,
    this.celular,
    this.direccion,
    required this.audit,
  });

  final int id;
  final String nombres;
  final String? apellidoPaterno;
  final String? apellidoMaterno;
  final String? cedulaONit;
  final String? celular;
  final String? direccion;
  final AuditFields audit;

  /// `id = 1` es el cliente genérico "Consumidor Final" creado en el seed inicial.
  bool get isConsumidorFinal => id == 1;

  String get nombreCompleto {
    final parts = <String>[
      nombres.trim(),
      if (apellidoPaterno != null && apellidoPaterno!.trim().isNotEmpty)
        apellidoPaterno!.trim(),
      if (apellidoMaterno != null && apellidoMaterno!.trim().isNotEmpty)
        apellidoMaterno!.trim(),
    ];
    return parts.join(' ');
  }

  factory ClienteModel.fromMap(Map<String, Object?> map) {
    return ClienteModel(
      id: map['id'] as int,
      nombres: map['nombres'] as String,
      apellidoPaterno: map['apellido_paterno'] as String?,
      apellidoMaterno: map['apellido_materno'] as String?,
      cedulaONit: map['cedula_o_nit'] as String?,
      celular: map['celular'] as String?,
      direccion: map['direccion'] as String?,
      audit: AuditFields.fromMap(map),
    );
  }
}

/// Modelo de dominio para `marcas_proveedores`.
class MarcaProveedorModel {
  const MarcaProveedorModel({
    required this.id,
    required this.nombreMarca,
    required this.nombreEmpresa,
    required this.nombreProveedor,
    this.celular,
    this.nit,
    this.direccion,
    this.correo,
    this.observaciones,
    required this.audit,
  });

  final int id;
  final String nombreMarca;
  final String nombreEmpresa;
  final String nombreProveedor;
  final String? celular;
  final String? nit;
  final String? direccion;
  final String? correo;
  final String? observaciones;
  final AuditFields audit;

  String get etiquetaCompleta => '$nombreMarca — $nombreEmpresa';

  factory MarcaProveedorModel.fromMap(Map<String, Object?> map) {
    return MarcaProveedorModel(
      id: map['id'] as int,
      nombreMarca: map['nombre_marca'] as String,
      nombreEmpresa: map['nombre_empresa'] as String,
      nombreProveedor: map['nombre_proveedor'] as String,
      celular: map['celular'] as String?,
      nit: map['nit'] as String?,
      direccion: map['direccion'] as String?,
      correo: map['correo'] as String?,
      observaciones: map['observaciones'] as String?,
      audit: AuditFields.fromMap(map),
    );
  }
}

/// Modelo de dominio para `categorias`.
class CategoriaModel {
  const CategoriaModel({
    required this.id,
    required this.nombre,
    this.descripcion,
    this.colorHex,
    required this.audit,
  });

  final int id;
  final String nombre;
  final String? descripcion;
  final String? colorHex;
  final AuditFields audit;

  factory CategoriaModel.fromMap(Map<String, Object?> map) {
    return CategoriaModel(
      id: map['id'] as int,
      nombre: map['nombre'] as String,
      descripcion: map['descripcion'] as String?,
      colorHex: map['color_hex'] as String?,
      audit: AuditFields.fromMap(map),
    );
  }
}

/// Modelo de dominio para `configuracion_app`.
class ConfiguracionAppModel {
  const ConfiguracionAppModel({
    required this.id,
    required this.sucursalActivaId,
    required this.monedaSimbolo,
    required this.prefijoRecibo,
    required this.ultimoNumeroRecibo,
    required this.diasAlertaVencimiento,
    required this.estrategiaLotes,
    required this.audit,
  });

  final int id;
  final int sucursalActivaId;
  final String monedaSimbolo;
  final String prefijoRecibo;
  final int ultimoNumeroRecibo;
  final int diasAlertaVencimiento;
  final String estrategiaLotes;
  final AuditFields audit;

  factory ConfiguracionAppModel.fromMap(Map<String, Object?> map) {
    return ConfiguracionAppModel(
      id: map['id'] as int,
      sucursalActivaId: map['sucursal_activa_id'] as int,
      monedaSimbolo: map['moneda_simbolo'] as String,
      prefijoRecibo: map['prefijo_recibo'] as String,
      ultimoNumeroRecibo: map['ultimo_numero_recibo'] as int,
      diasAlertaVencimiento: map['dias_alerta_vencimiento'] as int,
      estrategiaLotes: map['estrategia_lotes'] as String,
      audit: AuditFields.fromMap(map),
    );
  }
}
