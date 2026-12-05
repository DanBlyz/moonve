import '../../../core/models/audit_fields.dart';

/// Modelo de dominio para la entidad `usuarios`.
///
/// Alineado con `docs/02_Arquitectura/Modelo_de_Datos.md` y
/// `docs/03_Modulos/00_Autenticacion_y_Usuarios.md`.
class UsuarioModel {
  const UsuarioModel({
    required this.id,
    required this.nombres,
    required this.apellidoPaterno,
    this.apellidoMaterno,
    required this.cedula,
    this.celular,
    required this.nombreUsuario,
    this.sucursalId,
    required this.huellaHabilitada,
    required this.audit,
  });

  final int id;
  final String nombres;
  final String apellidoPaterno;
  final String? apellidoMaterno;
  final String cedula;
  final String? celular;
  final String nombreUsuario;
  final int? sucursalId;
  final bool huellaHabilitada;
  final AuditFields audit;

  /// El usuario con `id = 1` es el administrador raíz y único habilitado
  /// para registrar nuevos usuarios (`ADR-003`).
  bool get isRootAdmin => id == 1;

  String get nombreCompleto {
    final parts = <String>[
      nombres.trim(),
      apellidoPaterno.trim(),
      if (apellidoMaterno != null && apellidoMaterno!.trim().isNotEmpty)
        apellidoMaterno!.trim(),
    ];
    return parts.join(' ');
  }

  factory UsuarioModel.fromMap(Map<String, Object?> map) {
    return UsuarioModel(
      id: map['id'] as int,
      nombres: map['nombres'] as String,
      apellidoPaterno: map['apellido_paterno'] as String,
      apellidoMaterno: map['apellido_materno'] as String?,
      cedula: map['cedula'] as String,
      celular: map['celular'] as String?,
      nombreUsuario: map['nombre_usuario'] as String,
      sucursalId: map['sucursal_id'] as int?,
      huellaHabilitada: (map['huella_habilitada'] as int? ?? 0) == 1,
      audit: AuditFields.fromMap(map),
    );
  }

  UsuarioModel copyWith({
    String? nombres,
    String? apellidoPaterno,
    String? apellidoMaterno,
    String? cedula,
    String? celular,
    String? nombreUsuario,
    int? sucursalId,
    bool? huellaHabilitada,
    AuditFields? audit,
  }) {
    return UsuarioModel(
      id: id,
      nombres: nombres ?? this.nombres,
      apellidoPaterno: apellidoPaterno ?? this.apellidoPaterno,
      apellidoMaterno: apellidoMaterno ?? this.apellidoMaterno,
      cedula: cedula ?? this.cedula,
      celular: celular ?? this.celular,
      nombreUsuario: nombreUsuario ?? this.nombreUsuario,
      sucursalId: sucursalId ?? this.sucursalId,
      huellaHabilitada: huellaHabilitada ?? this.huellaHabilitada,
      audit: audit ?? this.audit,
    );
  }
}

/// Opción ligera de sucursal para selectores del módulo de usuarios.
class SucursalOption {
  const SucursalOption({
    required this.id,
    required this.nombre,
  });

  final int id;
  final String nombre;
}
