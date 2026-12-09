import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Guarda temporalmente el archivo de migración y abre el diálogo nativo
/// para compartirlo (Quick Share, Bluetooth, WhatsApp, Drive o Guardar).
Future<void> shareMigrationFile({
  required Uint8List bytes,
  required String fileName,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile(file.path, name: fileName, mimeType: 'application/json'),
      ],
      fileNameOverrides: [fileName],
      subject: 'Migración de datos Moonve',
      text: 'Respaldo completo de Moonve ($fileName)',
    ),
  );
}
