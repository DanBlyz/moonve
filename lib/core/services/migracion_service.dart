import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../database/database_helper.dart';
import '../database/db_tables.dart';
import 'migration_file_sharer.dart';

/// Excepción controlada para errores de exportación o carga de migración.
class MigracionException implements Exception {
  const MigracionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Resumen informativo de una exportación o importación de datos Moonve.
class MigracionResumen {
  const MigracionResumen({
    required this.fileName,
    required this.exportedAt,
    required this.exportedBy,
    required this.conteosPorTabla,
  });

  final String fileName;
  final DateTime exportedAt;
  final String exportedBy;
  final Map<String, int> conteosPorTabla;

  int get totalRegistros =>
      conteosPorTabla.values.fold<int>(0, (sum, count) => sum + count);
}

/// Servicio de Migración Completa ("Migrar" y "Cargar Migración") de Moonve.
///
/// Exporta e importa las **13 tablas SQLite** en un archivo JSON portable
/// (`moonve_migracion_YYYYMMDD_HHMM.json`), con validación estructural,
/// transacción atómica, verificación `PRAGMA foreign_key_check` y restauración
/// de `sqlite_sequence`.
class MigracionService {
  MigracionService({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  static const String _appSignature = 'moonve';
  static const int _supportedSchemaVersion = 1;

  /// Orden de tablas para exportación/inserción.
  static const List<String> orderedTables = [
    DbTables.sucursales,
    DbTables.usuarios,
    DbTables.clientes,
    DbTables.marcasProveedores,
    DbTables.categorias,
    DbTables.productos,
    DbTables.lotes,
    DbTables.movimientos,
    DbTables.cajas,
    DbTables.ventas,
    DbTables.movimientosCaja,
    DbTables.detalleVentas,
    DbTables.configuracionApp,
  ];

  /// Tablas que usan `AUTOINCREMENT` en SQLite.
  static const Set<String> _autoIncrementTables = {
    DbTables.sucursales,
    DbTables.usuarios,
    DbTables.clientes,
    DbTables.marcasProveedores,
    DbTables.categorias,
    DbTables.productos,
    DbTables.lotes,
    DbTables.movimientos,
    DbTables.cajas,
    DbTables.ventas,
    DbTables.movimientosCaja,
    DbTables.detalleVentas,
  };

  /// Construye el payload JSON en bytes con las 13 tablas completas.
  Future<({Uint8List bytes, MigracionResumen resumen})> generarBackupBytes({
    required String exportedByUsername,
    DateTime? now,
  }) async {
    final db = await _dbHelper.database;
    final timestamp = now ?? DateTime.now();

    final tablesData = <String, List<Map<String, Object?>>>{};
    final conteos = <String, int>{};

    for (final table in orderedTables) {
      final rows = await db.query(table, orderBy: 'id ASC');
      tablesData[table] = rows;
      conteos[table] = rows.length;
    }

    final payload = <String, Object?>{
      'app': _appSignature,
      'dbVersion': _supportedSchemaVersion,
      'exportedAt': timestamp.toIso8601String(),
      'exportedBy': exportedByUsername,
      'tables': tablesData,
    };

    final jsonString = const JsonEncoder.withIndent('  ').convert(payload);
    final bytes = Uint8List.fromList(utf8.encode(jsonString));
    final fileName = _buildFileName(timestamp);

    return (
      bytes: bytes,
      resumen: MigracionResumen(
        fileName: fileName,
        exportedAt: timestamp,
        exportedBy: exportedByUsername,
        conteosPorTabla: conteos,
      ),
    );
  }

  /// Ejecuta el flujo completo de **"Migrar"**: exporta SQLite y abre compartir/descargar.
  Future<MigracionResumen> exportarYCompartir({
    required String exportedByUsername,
  }) async {
    final result = await generarBackupBytes(
      exportedByUsername: exportedByUsername,
    );
    await shareMigrationFile(
      bytes: result.bytes,
      fileName: result.resumen.fileName,
    );
    return result.resumen;
  }

  /// Abre el selector nativo de archivos para elegir un backup `.json` de Moonve.
  Future<({Uint8List bytes, String fileName})?> seleccionarArchivoMigracion() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Seleccionar archivo de migración Moonve',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    return (bytes: bytes, fileName: picked.name);
  }

  /// Valida un archivo de migración sin modificar aún la base de datos.
  MigracionResumen inspeccionarBackupBytes({
    required Uint8List bytes,
    required String fileName,
  }) {
    final parsed = _parseAndValidate(bytes);
    return MigracionResumen(
      fileName: fileName,
      exportedAt: parsed.exportedAt,
      exportedBy: parsed.exportedBy,
      conteosPorTabla: {
        for (final entry in parsed.tables.entries) entry.key: entry.value.length,
      },
    );
  }

  /// Ejecuta el flujo atómico de **"Cargar Migración"**:
  /// valida el archivo, reemplaza las 13 tablas en una sola transacción SQLite,
  /// restaura secuencias `AUTOINCREMENT` y comprueba integridad referencial.
  Future<MigracionResumen> importarDesdeBytes({
    required Uint8List bytes,
    String fileName = 'migracion.json',
  }) async {
    final parsed = _parseAndValidate(bytes);
    final db = await _dbHelper.database;

    await db.execute('PRAGMA foreign_keys = OFF');
    try {
      await db.transaction((txn) async {
        // 1. Limpiar las 13 tablas en orden inverso.
        for (final table in orderedTables.reversed) {
          await txn.delete(table);
        }

        // 2. Insertar los registros importados de las 13 tablas.
        for (final table in orderedTables) {
          final rows = parsed.tables[table] ?? const [];
          for (final row in rows) {
            await txn.insert(table, row);
          }

          // 3. Sincronizar sqlite_sequence para evitar colisión de IDs nuevos.
          if (_autoIncrementTables.contains(table)) {
            final maxRows = await txn.rawQuery(
              'SELECT COALESCE(MAX(id), 0) AS max_id FROM $table',
            );
            final maxId = (maxRows.first['max_id'] as int?) ?? 0;
            await txn.delete(
              'sqlite_sequence',
              where: 'name = ?',
              whereArgs: [table],
            );
            if (maxId > 0) {
              await txn.insert('sqlite_sequence', {
                'name': table,
                'seq': maxId,
              });
            }
          }
        }

        // 4. Validar integridad de claves foráneas antes de confirmar commit.
        final fkErrors = await txn.rawQuery('PRAGMA foreign_key_check');
        if (fkErrors.isNotEmpty) {
          throw const MigracionException(
            'El archivo de migración contiene referencias inválidas entre tablas. '
            'No se realizaron cambios.',
          );
        }
      });
    } finally {
      await db.execute('PRAGMA foreign_keys = ON');
    }

    return MigracionResumen(
      fileName: fileName,
      exportedAt: parsed.exportedAt,
      exportedBy: parsed.exportedBy,
      conteosPorTabla: {
        for (final entry in parsed.tables.entries) entry.key: entry.value.length,
      },
    );
  }

  _ParsedBackup _parseAndValidate(Uint8List bytes) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const MigracionException(
        'El archivo seleccionado no es un archivo JSON válido de Moonve.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const MigracionException(
        'Formato de archivo inválido: se esperaba un respaldo de Moonve.',
      );
    }

    if (decoded['app'] != _appSignature) {
      throw const MigracionException(
        'Este archivo no corresponde a una migración de Moonve.',
      );
    }

    final dbVersion = decoded['dbVersion'];
    if (dbVersion is! int ||
        dbVersion < 1 ||
        dbVersion > _supportedSchemaVersion) {
      throw const MigracionException(
        'Versión de migración incompatible con esta versión de Moonve.',
      );
    }

    final rawTables = decoded['tables'];
    if (rawTables is! Map<String, dynamic>) {
      throw const MigracionException(
        'El archivo de migración no contiene las tablas de datos.',
      );
    }

    final tables = <String, List<Map<String, Object?>>>{};
    for (final table in orderedTables) {
      final rawList = rawTables[table];
      if (rawList is! List) {
        throw MigracionException(
          'Falta la tabla obligatoria "$table" en el archivo de migración.',
        );
      }
      final parsedRows = <Map<String, Object?>>[];
      for (final item in rawList) {
        if (item is! Map) {
          throw MigracionException(
            'Registro con formato inválido dentro de la tabla "$table".',
          );
        }
        parsedRows.add(
          item.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
      tables[table] = parsedRows;
    }

    // Validar que existan usuarios activos (incluyendo admin id = 1) y configuración.
    final usuarios = tables[DbTables.usuarios]!;
    final hasActiveAdmin = usuarios.any(
      (u) => u['id'] == 1 && (u['activo'] == 1 || u['activo'] == true),
    );
    if (!hasActiveAdmin) {
      throw const MigracionException(
        'El archivo de migración no contiene un usuario administrador válido (id = 1).',
      );
    }

    if (tables[DbTables.sucursales]!.isEmpty ||
        tables[DbTables.configuracionApp]!.isEmpty) {
      throw const MigracionException(
        'El archivo de migración no contiene sucursal ni configuración inicial.',
      );
    }

    final exportedAtRaw = decoded['exportedAt'] as String?;
    final exportedAt = exportedAtRaw != null
        ? DateTime.tryParse(exportedAtRaw) ?? DateTime.now()
        : DateTime.now();
    final exportedBy = (decoded['exportedBy'] as String?) ?? 'desconocido';

    return _ParsedBackup(
      exportedAt: exportedAt,
      exportedBy: exportedBy,
      tables: tables,
    );
  }

  String _buildFileName(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'moonve_migracion_$y$m${d}_$hh$mm.json';
  }
}

class _ParsedBackup {
  const _ParsedBackup({
    required this.exportedAt,
    required this.exportedBy,
    required this.tables,
  });

  final DateTime exportedAt;
  final String exportedBy;
  final Map<String, List<Map<String, Object?>>> tables;
}
