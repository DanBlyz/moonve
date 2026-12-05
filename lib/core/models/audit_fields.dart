import '../database/db_tables.dart';

/// Bloque estándar de auditoría y borrado lógico para todas las entidades.
class AuditFields {
  const AuditFields({
    required this.usuarioCreadorId,
    required this.fechaCreacion,
    this.usuarioModificadorId,
    this.fechaModificacion,
    this.usuarioEliminadorId,
    this.fechaEliminacion,
    this.activo = true,
  });

  final int usuarioCreadorId;
  final DateTime fechaCreacion;
  final int? usuarioModificadorId;
  final DateTime? fechaModificacion;
  final int? usuarioEliminadorId;
  final DateTime? fechaEliminacion;
  final bool activo;

  factory AuditFields.fromMap(Map<String, Object?> map) {
    return AuditFields(
      usuarioCreadorId: map[AuditCols.usuarioCreadorId] as int,
      fechaCreacion: DateTime.parse(map[AuditCols.fechaCreacion] as String),
      usuarioModificadorId: map[AuditCols.usuarioModificadorId] as int?,
      fechaModificacion: map[AuditCols.fechaModificacion] != null
          ? DateTime.parse(map[AuditCols.fechaModificacion] as String)
          : null,
      usuarioEliminadorId: map[AuditCols.usuarioEliminadorId] as int?,
      fechaEliminacion: map[AuditCols.fechaEliminacion] != null
          ? DateTime.parse(map[AuditCols.fechaEliminacion] as String)
          : null,
      activo: (map[AuditCols.activo] as int? ?? 1) == 1,
    );
  }

  /// Campos de auditoría al crear un registro nuevo.
  static Map<String, Object?> createMap(int userId, {DateTime? now}) {
    final timestamp = (now ?? DateTime.now()).toIso8601String();
    return {
      AuditCols.usuarioCreadorId: userId,
      AuditCols.fechaCreacion: timestamp,
      AuditCols.activo: 1,
    };
  }

  /// Campos de auditoría al modificar un registro existente.
  static Map<String, Object?> updateMap(int userId, {DateTime? now}) {
    final timestamp = (now ?? DateTime.now()).toIso8601String();
    return {
      AuditCols.usuarioModificadorId: userId,
      AuditCols.fechaModificacion: timestamp,
    };
  }

  /// Campos de auditoría al realizar borrado lógico.
  static Map<String, Object?> softDeleteMap(int userId, {DateTime? now}) {
    final timestamp = (now ?? DateTime.now()).toIso8601String();
    return {
      AuditCols.usuarioEliminadorId: userId,
      AuditCols.fechaEliminacion: timestamp,
      AuditCols.activo: 0,
    };
  }
}
