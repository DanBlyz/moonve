import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moonve/app/app.dart';
import 'package:moonve/app/theme/moonve_colors.dart';
import 'package:moonve/app/theme/theme_provider.dart';
import 'package:moonve/core/database/db_tables.dart';
import 'package:moonve/core/models/audit_fields.dart';
import 'package:moonve/core/services/password_service.dart';
import 'package:moonve/core/utils/formatters.dart';
import 'package:moonve/features/auth/domain/usuario_model.dart';
import 'package:moonve/features/auth/presentation/auth_provider.dart';

UsuarioModel _fakeUser({required int id, required String username}) {
  return UsuarioModel(
    id: id,
    nombres: id == 1 ? 'Administrador' : 'Vendedor',
    apellidoPaterno: 'Moonve',
    cedula: '1000$id',
    nombreUsuario: username,
    sucursalId: 1,
    huellaHabilitada: false,
    audit: AuditFields(
      usuarioCreadorId: 1,
      fechaCreacion: DateTime(2026, 12, 4),
    ),
  );
}

void main() {
  group('PasswordService', () {
    test('genera hash con salt y verifica contraseñas correctamente', () {
      final hash1 = PasswordService.hashPassword('admin1234');
      final hash2 = PasswordService.hashPassword('admin1234');

      expect(hash1, isNot(equals(hash2)));
      expect(PasswordService.verifyPassword('admin1234', hash1), isTrue);
      expect(PasswordService.verifyPassword('incorrecta', hash1), isFalse);
      expect(PasswordService.verifyPassword('admin1234', 'invalido'), isFalse);
    });
  });

  group('AuditFields', () {
    test('construye mapas estándar de creación, actualización y borrado lógico', () {
      final now = DateTime(2026, 12, 4, 18, 30);
      final created = AuditFields.createMap(1, now: now);
      expect(created[AuditCols.usuarioCreadorId], 1);
      expect(created[AuditCols.activo], 1);
      expect(created[AuditCols.fechaCreacion], now.toIso8601String());

      final updated = AuditFields.updateMap(2, now: now);
      expect(updated[AuditCols.usuarioModificadorId], 2);
      expect(updated[AuditCols.fechaModificacion], now.toIso8601String());

      final deleted = AuditFields.softDeleteMap(1, now: now);
      expect(deleted[AuditCols.usuarioEliminadorId], 1);
      expect(deleted[AuditCols.activo], 0);
      expect(deleted[AuditCols.fechaEliminacion], now.toIso8601String());
    });
  });

  group('MoonveFormatters', () {
    test('formatea montos en Bs y redondea a 2 decimales', () {
      expect(MoonveFormatters.money(125.5), 'Bs 125.50');
      expect(MoonveFormatters.roundMoney(10.126), 10.13);
    });
  });

  group('Módulo 00 — Autenticación, permisos y navegación', () {
    testWidgets('sin sesión activa muestra la pantalla de Login', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const MoonveApp());
      await tester.pumpAndSettle();

      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.text('Nombre de usuario'), findsOneWidget);
      expect(find.text('Contraseña'), findsOneWidget);
      expect(find.text('Ingresar'), findsOneWidget);
    });

    testWidgets('usuario raíz (id = 1) ve las 4 pestañas y la opción Usuarios', (
      WidgetTester tester,
    ) async {
      final auth = AuthProvider(initialUser: _fakeUser(id: 1, username: 'admin'));
      await tester.pumpWidget(MoonveApp(authProvider: auth));

      expect(find.text('Productos'), findsWidgets);
      expect(find.text('Ingresos'), findsOneWidget);
      expect(find.text('Ventas'), findsOneWidget);
      expect(find.text('Más'), findsOneWidget);

      await tester.tap(find.text('Más'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Control de Cajas'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Sucursales'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Sucursales'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Usuarios'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Usuarios'), findsOneWidget);
    });

    testWidgets('usuario normal (id != 1) NO ve la opción de registrar Usuarios', (
      WidgetTester tester,
    ) async {
      final auth = AuthProvider(initialUser: _fakeUser(id: 2, username: 'cajero'));
      await tester.pumpWidget(MoonveApp(authProvider: auth));

      await tester.tap(find.text('Más'));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.scrollUntilVisible(
        find.text('Cerrar Sesión'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Sucursales'), findsNothing);
      expect(find.text('Usuarios'), findsNothing);
      expect(find.text('Mi Perfil y Huella Digital'), findsOneWidget);
    });

    testWidgets('expone extensión semántica en modo oscuro', (
      WidgetTester tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final auth = AuthProvider(initialUser: _fakeUser(id: 1, username: 'admin'));
      await tester.pumpWidget(MoonveApp(authProvider: auth));
      final context = tester.element(find.byType(NavigationBar));

      expect(Theme.of(context).brightness, Brightness.dark);
      expect(context.semanticColors.success, MoonveSemanticColors.dark.success);
    });

    testWidgets('permite cambiar manualmente a tema Claro desde Más aunque el móvil esté en Oscuro', (
      WidgetTester tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final auth = AuthProvider(initialUser: _fakeUser(id: 1, username: 'admin'));
      final theme = ThemeProvider(initialMode: ThemeMode.system);
      await tester.pumpWidget(MoonveApp(authProvider: auth, themeProvider: theme));

      expect(
        Theme.of(tester.element(find.byType(NavigationBar))).brightness,
        Brightness.dark,
      );

      await tester.tap(find.text('Más'));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.scrollUntilVisible(
        find.text('Claro'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Claro'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Claro'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(theme.themeMode, ThemeMode.light);
      expect(
        Theme.of(tester.element(find.byType(NavigationBar))).brightness,
        Brightness.light,
      );
    });
  });
}
