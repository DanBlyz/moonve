import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Servicio de autenticación biométrica (huella digital) + almacenamiento seguro
/// del usuario vinculado en este dispositivo.
class BiometricAuthService {
  BiometricAuthService({
    LocalAuthentication? localAuth,
    FlutterSecureStorage? secureStorage,
  }) : _localAuth = localAuth ?? LocalAuthentication(),
       _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final LocalAuthentication _localAuth;
  final FlutterSecureStorage _secureStorage;

  static const String _keyUserId = 'moonve_biometric_user_id';
  static const String _keyUsername = 'moonve_biometric_username';

  /// Indica si el dispositivo soporta y tiene biometría configurada.
  Future<bool> isBiometricAvailable() async {
    if (kIsWeb) return false;
    try {
      final isSupported = await _localAuth.isDeviceSupported();
      if (!isSupported) return false;
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!canCheck) return false;
      final enrolled = await _localAuth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on LocalAuthException {
      return false;
    }
  }

  /// Solicita autenticación por huella digital / biometría al sistema operativo.
  Future<bool> authenticate({
    String reason = 'Verifica tu huella digital para ingresar a Moonve',
  }) async {
    if (kIsWeb) return false;
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on LocalAuthException {
      return false;
    }
  }

  /// Obtiene el ID del usuario vinculado a huella digital en este móvil.
  Future<int?> getSavedBiometricUserId() async {
    try {
      final raw = await _secureStorage.read(key: _keyUserId);
      if (raw == null) return null;
      return int.tryParse(raw);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Obtiene el nombre de usuario vinculado a huella digital para mostrarlo en el login.
  Future<String?> getSavedBiometricUsername() async {
    try {
      return await _secureStorage.read(key: _keyUsername);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Vincula un usuario al acceso por huella digital en almacenamiento seguro.
  Future<void> saveBiometricUser({
    required int userId,
    required String username,
  }) async {
    await _secureStorage.write(key: _keyUserId, value: userId.toString());
    await _secureStorage.write(key: _keyUsername, value: username);
  }

  /// Elimina el vínculo biométrico del dispositivo.
  Future<void> clearBiometricUser() async {
    try {
      await _secureStorage.delete(key: _keyUserId);
      await _secureStorage.delete(key: _keyUsername);
    } on MissingPluginException {
      // Ignorar en entornos de prueba sin plugin nativo.
    } on PlatformException {
      // Ignorar si el almacenamiento no está disponible.
    }
  }
}
