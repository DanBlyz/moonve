import 'dart:typed_data';

/// Stub por defecto para compartir archivos de migración.
Future<void> shareMigrationFile({
  required Uint8List bytes,
  required String fileName,
}) {
  throw UnsupportedError('Plataforma no soportada para compartir archivos.');
}
