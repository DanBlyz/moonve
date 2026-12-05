import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

bool _initialized = false;

/// Inicializa `databaseFactory` con SQLite FFI en escritorio (Windows/Linux/macOS).
/// En Android e iOS mantiene el driver nativo de `sqflite`.
void initializeDatabaseFactory() {
  if (_initialized) return;
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  _initialized = true;
}
