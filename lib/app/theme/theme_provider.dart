import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

/// Gestiona la preferencia de tema de Moonve (`Sistema`, `Claro` u `Oscuro`)
/// persistida localmente en el dispositivo (`ADR-005`).
class ThemeProvider extends ChangeNotifier {
  ThemeProvider({
    FlutterSecureStorage? storage,
    ThemeMode initialMode = ThemeMode.system,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _themeMode = initialMode;

  static const String _storageKey = 'moonve_theme_mode';

  final FlutterSecureStorage _storage;
  ThemeMode _themeMode;

  ThemeMode get themeMode => _themeMode;

  String get currentLabel => switch (_themeMode) {
    ThemeMode.system => 'Automático (Sistema)',
    ThemeMode.light => 'Claro',
    ThemeMode.dark => 'Oscuro',
  };

  /// Carga la preferencia guardada en el dispositivo al iniciar la app.
  Future<void> loadSavedTheme() async {
    try {
      final saved = await _storage.read(key: _storageKey);
      final parsed = _fromStorage(saved);
      if (parsed != _themeMode) {
        _themeMode = parsed;
        notifyListeners();
      }
    } on MissingPluginException {
      // Ignorar en entornos de prueba sin plugin nativo.
    } on PlatformException {
      // Mantener ThemeMode.system por defecto.
    }
  }

  /// Actualiza el tema inmediatamente y guarda la preferencia localmente.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      await _storage.write(key: _storageKey, value: _toStorage(mode));
    } on MissingPluginException {
      // Ignorar en entornos de prueba.
    } on PlatformException {
      // Ignorar si el almacenamiento local no está disponible.
    }
  }

  static String _toStorage(ThemeMode mode) => switch (mode) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };

  static ThemeMode _fromStorage(String? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
}
