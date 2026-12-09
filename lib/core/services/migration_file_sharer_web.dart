import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

/// Descarga / comparte el archivo de migración en navegadores (Edge/Chrome).
Future<void> shareMigrationFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(bytes, name: fileName, mimeType: 'application/json'),
      ],
      fileNameOverrides: [fileName],
      subject: 'Migración de datos Moonve',
      downloadFallbackEnabled: true,
    ),
  );
}
