import 'package:material_ui/material_ui.dart';

import '../data/auth_repository.dart';
import '../data/biometric_auth_service.dart';
import '../domain/usuario_model.dart';

/// Estado global de autenticación y sesión activa de Moonve.
class AuthProvider extends ChangeNotifier {
  AuthProvider({
    AuthRepository? repository,
    BiometricAuthService? biometricService,
    UsuarioModel? initialUser,
  }) : _repository = repository ?? AuthRepository(),
       _biometricService = biometricService ?? BiometricAuthService(),
       _currentUser = initialUser;

  final AuthRepository _repository;
  final BiometricAuthService _biometricService;

  UsuarioModel? _currentUser;
  bool _isLoading = false;
  bool _isBiometricAvailable = false;
  int? _biometricUserId;
  String? _biometricUsername;
  String? _errorMessage;

  UsuarioModel? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;
  bool get isRootAdmin => _currentUser?.isRootAdmin ?? false;
  bool get isLoading => _isLoading;
  bool get isBiometricAvailable => _isBiometricAvailable;
  String? get biometricUsername => _biometricUsername;
  bool get canUseBiometricLogin =>
      _isBiometricAvailable && _biometricUserId != null;
  String? get errorMessage => _errorMessage;

  AuthRepository get repository => _repository;

  /// Carga el estado biométrico del dispositivo al iniciar la pantalla de login.
  Future<void> initialize() async {
    _isBiometricAvailable = await _biometricService.isBiometricAvailable();
    if (_isBiometricAvailable) {
      _biometricUserId = await _biometricService.getSavedBiometricUserId();
      _biometricUsername = await _biometricService.getSavedBiometricUsername();
    } else {
      _biometricUserId = null;
      _biometricUsername = null;
    }
    notifyListeners();
  }

  /// Inicia sesión con nombre de usuario y contraseña.
  Future<bool> loginWithCredentials({
    required String username,
    required String password,
  }) async {
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();

    try {
      final user = await _repository.loginWithCredentials(
        username: username,
        password: password,
      );
      if (user == null) {
        _errorMessage = 'Usuario o contraseña incorrectos.';
        return false;
      }
      _currentUser = user;
      return true;
    } catch (e) {
      _errorMessage = 'Error al iniciar sesión: $e';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Inicia sesión mediante huella digital para el usuario vinculado al móvil.
  Future<bool> loginWithBiometrics() async {
    _errorMessage = null;
    if (!canUseBiometricLogin) {
      _errorMessage = 'La huella digital no está configurada en este dispositivo.';
      notifyListeners();
      return false;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final verified = await _biometricService.authenticate(
        reason: 'Usa tu huella digital para ingresar a Moonve',
      );
      if (!verified) {
        _errorMessage = 'Autenticación por huella cancelada o fallida.';
        return false;
      }

      final userId = _biometricUserId;
      if (userId == null) {
        _errorMessage = 'No hay un usuario vinculado a huella digital.';
        return false;
      }

      final user = await _repository.getActiveUserById(userId);
      if (user == null || !user.huellaHabilitada) {
        await _biometricService.clearBiometricUser();
        _biometricUserId = null;
        _biometricUsername = null;
        _errorMessage =
            'El acceso con huella fue deshabilitado. Ingresa con tu contraseña.';
        return false;
      }

      _currentUser = user;
      return true;
    } catch (e) {
      _errorMessage = 'No se pudo completar el acceso biométrico: $e';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Activa o desactiva el acceso por huella digital para el usuario actual.
  Future<String?> toggleBiometric(bool enable) async {
    final user = _currentUser;
    if (user == null) return 'No hay sesión activa.';

    if (enable) {
      final available = await _biometricService.isBiometricAvailable();
      if (!available) {
        return 'Este dispositivo no tiene huella digital configurada.';
      }
      final verified = await _biometricService.authenticate(
        reason: 'Confirma tu huella digital para activar el acceso rápido',
      );
      if (!verified) {
        return 'No se pudo verificar tu huella digital.';
      }
      await _repository.setBiometricEnabled(userId: user.id, enabled: true);
      await _biometricService.saveBiometricUser(
        userId: user.id,
        username: user.nombreUsuario,
      );
      _isBiometricAvailable = true;
      _biometricUserId = user.id;
      _biometricUsername = user.nombreUsuario;
      _currentUser = user.copyWith(huellaHabilitada: true);
      notifyListeners();
      return null;
    } else {
      await _repository.setBiometricEnabled(userId: user.id, enabled: false);
      if (_biometricUserId == user.id) {
        await _biometricService.clearBiometricUser();
        _biometricUserId = null;
        _biometricUsername = null;
      }
      _currentUser = user.copyWith(huellaHabilitada: false);
      notifyListeners();
      return null;
    }
  }

  /// Cambia la contraseña del usuario en sesión.
  Future<String?> changeOwnPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final user = _currentUser;
    if (user == null) return 'No hay sesión activa.';

    try {
      await _repository.changeOwnPassword(
        userId: user.id,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      return 'Error al actualizar contraseña: $e';
    }
  }

  /// Refresca los datos del usuario actual desde SQLite (ej. tras editarse).
  Future<void> refreshCurrentUser() async {
    final user = _currentUser;
    if (user == null) return;
    final fresh = await _repository.getActiveUserById(user.id);
    if (fresh != null) {
      _currentUser = fresh;
      notifyListeners();
    }
  }

  /// Cierra la sesión actual regresando a la pantalla de Login.
  void logout() {
    _currentUser = null;
    _errorMessage = null;
    notifyListeners();
  }

  /// Limpia vínculo biométrico local y cierra sesión tras cargar una migración.
  Future<void> clearBiometricAndLogout() async {
    await _biometricService.clearBiometricUser();
    _biometricUserId = null;
    _biometricUsername = null;
    _currentUser = null;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }
}
