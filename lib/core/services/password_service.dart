import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Servicio criptográfico local para hash y verificación de contraseñas.
///
/// Almacena el formato `saltBase64:hashHex` usando SHA-256 con salt aleatorio.
class PasswordService {
  const PasswordService._();

  static const int _saltBytes = 16;

  /// Genera un hash con salt aleatorio para persistir en `usuarios.password_hash`.
  static String hashPassword(String plainPassword) {
    final random = Random.secure();
    final salt = List<int>.generate(_saltBytes, (_) => random.nextInt(256));
    final saltBase64 = base64UrlEncode(salt);
    final digest = _computeDigest(saltBase64, plainPassword);
    return '$saltBase64:$digest';
  }

  /// Verifica una contraseña en texto plano contra el valor `salt:hash` guardado.
  static bool verifyPassword(String plainPassword, String storedHash) {
    final parts = storedHash.split(':');
    if (parts.length != 2) return false;
    final saltBase64 = parts[0];
    final expectedDigest = parts[1];
    final actualDigest = _computeDigest(saltBase64, plainPassword);
    return _constantTimeEquals(expectedDigest, actualDigest);
  }

  static String _computeDigest(String saltBase64, String plainPassword) {
    final bytes = utf8.encode('$saltBase64:$plainPassword');
    return sha256.convert(bytes).toString();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
