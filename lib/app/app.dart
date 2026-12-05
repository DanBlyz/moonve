import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/services/data_refresh_notifier.dart';
import '../features/auth/presentation/auth_provider.dart';
import '../features/auth/presentation/login_screen.dart';
import 'navigation/main_navigation_shell.dart';
import 'theme/moonve_theme.dart';

/// Aplicación raíz de Moonve.
///
/// Usa `ThemeMode.system` para adaptarse automáticamente al modo claro/oscuro
/// configurado en el dispositivo móvil (`ADR-005`) y protege el acceso mediante
/// `AuthProvider` (`ADR-003`).
class MoonveApp extends StatelessWidget {
  const MoonveApp({
    super.key,
    this.authProvider,
  });

  /// Permite inyectar un `AuthProvider` configurado en pruebas.
  final AuthProvider? authProvider;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (authProvider != null)
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider!)
        else
          ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        ChangeNotifierProvider<DataRefreshNotifier>(
          create: (_) => DataRefreshNotifier(),
        ),
      ],
      child: MaterialApp(
        title: 'Moonve',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.system,
        theme: MoonveTheme.light(),
        darkTheme: MoonveTheme.dark(),
        home: const _AuthGate(),
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final isAuthenticated = context.select<AuthProvider, bool>(
      (auth) => auth.isAuthenticated,
    );
    return isAuthenticated ? const MainNavigationShell() : const LoginScreen();
  }
}
