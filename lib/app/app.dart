import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/services/data_refresh_notifier.dart';
import '../features/auth/presentation/auth_provider.dart';
import '../features/auth/presentation/login_screen.dart';
import 'navigation/main_navigation_shell.dart';
import 'theme/moonve_theme.dart';
import 'theme/theme_provider.dart';

/// Aplicación raíz de Moonve.
///
/// Soporta tema Claro, Oscuro y Automático del sistema (`ThemeProvider`)
/// y protege el acceso mediante `AuthProvider` (`ADR-003`).
class MoonveApp extends StatelessWidget {
  const MoonveApp({
    super.key,
    this.authProvider,
    this.themeProvider,
  });

  /// Permite inyectar un `AuthProvider` configurado en pruebas.
  final AuthProvider? authProvider;

  /// Permite inyectar un `ThemeProvider` configurado en pruebas.
  final ThemeProvider? themeProvider;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        if (authProvider != null)
          ChangeNotifierProvider<AuthProvider>.value(value: authProvider!)
        else
          ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
        if (themeProvider != null)
          ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider!)
        else
          ChangeNotifierProvider<ThemeProvider>(
            create: (_) => ThemeProvider()..loadSavedTheme(),
          ),
        ChangeNotifierProvider<DataRefreshNotifier>(
          create: (_) => DataRefreshNotifier(),
        ),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: 'Moonve',
          debugShowCheckedModeBanner: false,
          themeMode: theme.themeMode,
          theme: MoonveTheme.light(),
          darkTheme: MoonveTheme.dark(),
          home: const _AuthGate(),
        ),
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
