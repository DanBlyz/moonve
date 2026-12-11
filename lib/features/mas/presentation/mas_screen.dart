import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/theme_provider.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../auth/presentation/perfil_seguridad_screen.dart';
import '../../auth/presentation/usuarios_screen.dart';
import '../../cajas/presentation/cajas_screen.dart';
import '../../catalogos/presentation/categorias_screen.dart';
import '../../catalogos/presentation/clientes_screen.dart';
import '../../catalogos/presentation/configuracion_tienda_screen.dart';
import '../../catalogos/presentation/marcas_proveedores_screen.dart';
import '../../catalogos/presentation/migracion_screen.dart';
import '../../catalogos/presentation/sucursales_screen.dart';
import '../../inventario/presentation/movimientos_screen.dart';
import '../../reportes/presentation/reportes_screen.dart';
import '../../ventas/presentation/historial_ventas_screen.dart';

/// Pantalla hub de la pestaña "Más", agrupando el resto de módulos de Moonve.
///
/// Alineada con `docs/05_Diseno_UI_UX/Guia_de_Diseno.md`.
class MasScreen extends StatelessWidget {
  const MasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final themeProvider = context.watch<ThemeProvider>();
    final user = auth.currentUser;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Más opciones'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (user != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: colorScheme.primaryContainer,
                      foregroundColor: colorScheme.onPrimaryContainer,
                      child: Text(
                        user.nombres.isNotEmpty
                            ? user.nombres[0].toUpperCase()
                            : 'U',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.nombreCompleto,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            '@${user.nombreUsuario}${user.isRootAdmin ? ' • Administrador' : ''}',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          _SectionCard(
            title: 'Operación y Finanzas',
            items: [
              _MenuTile(
                icon: Icons.point_of_sale_rounded,
                title: 'Control de Cajas',
                subtitle: 'Apertura, movimientos (Efectivo/QR/Transf.) y cierre',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CajasScreen(),
                  ),
                ),
              ),
              _MenuTile(
                icon: Icons.swap_vert_rounded,
                title: 'Movimientos de Inventario',
                subtitle: 'Historial kardex de ingresos y salidas por lote',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MovimientosScreen(),
                  ),
                ),
              ),
              _MenuTile(
                icon: Icons.receipt_long_rounded,
                title: 'Historial de Ventas',
                subtitle: 'Recibos emitidos y detalle de cobros',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const HistorialVentasScreen(),
                  ),
                ),
              ),
              _MenuTile(
                icon: Icons.picture_as_pdf_rounded,
                title: 'Reportes (PDF)',
                subtitle: 'Utilidades, más consumidos, caja y alertas',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ReportesScreen(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Catálogos del Negocio',
            items: [
              _MenuTile(
                icon: Icons.people_alt_rounded,
                title: 'Clientes',
                subtitle: 'Registro y búsqueda de clientes',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ClientesScreen(),
                  ),
                ),
              ),
              _MenuTile(
                icon: Icons.local_shipping_rounded,
                title: 'Marcas - Proveedores',
                subtitle: 'Empresas, marcas, NIT y contactos',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MarcasProveedoresScreen(),
                  ),
                ),
              ),
              if (auth.isRootAdmin)
                _MenuTile(
                  icon: Icons.store_rounded,
                  title: 'Sucursales',
                  subtitle: 'Nombre y dirección de tiendas (solo administrador)',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SucursalesScreen(),
                    ),
                  ),
                ),
              _MenuTile(
                icon: Icons.category_rounded,
                title: 'Categorías',
                subtitle: 'Clasificación de productos',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CategoriasScreen(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _SectionCard(
            title: 'Administración y Seguridad',
            items: [
              if (auth.isRootAdmin)
                _MenuTile(
                  icon: Icons.manage_accounts_rounded,
                  title: 'Usuarios',
                  subtitle: 'Registro de usuarios (exclusivo administrador)',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UsuariosScreen(),
                    ),
                  ),
                ),
              _MenuTile(
                icon: Icons.fingerprint_rounded,
                title: 'Mi Perfil y Huella Digital',
                subtitle: 'Biometría y cambio de contraseña',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PerfilSeguridadScreen(),
                  ),
                ),
              ),
              _MenuTile(
                icon: Icons.tune_rounded,
                title: 'Configuración de Tienda',
                subtitle: 'Sucursal activa, correlativo de recibos y FEFO',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ConfiguracionTiendaScreen(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.palette_outlined,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Apariencia / Tema',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                themeProvider.currentLabel,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('Auto'),
                            icon: Icon(Icons.brightness_auto_rounded, size: 18),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('Claro'),
                            icon: Icon(Icons.light_mode_rounded, size: 18),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('Oscuro'),
                            icon: Icon(Icons.dark_mode_rounded, size: 18),
                          ),
                        ],
                        selected: {themeProvider.themeMode},
                        onSelectionChanged: (selection) {
                          themeProvider.setThemeMode(selection.first);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              _MenuTile(
                icon: Icons.sync_alt_rounded,
                title: 'Migrar / Cargar Migración',
                subtitle: 'Exportar o importar todos tus datos a otro celular',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const MigracionScreen(),
                  ),
                ),
              ),
              _MenuTile(
                icon: Icons.logout_rounded,
                title: 'Cerrar Sesión',
                subtitle: 'Salir de la cuenta actual',
                iconColor: colorScheme.error,
                onTap: () => _confirmLogout(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Deseas salir de tu cuenta actual en Moonve?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      context.read<AuthProvider>().logout();
    }
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.items,
  });

  final String title;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: textTheme.titleSmall?.copyWith(
              color: colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                items[i],
                if (i < items.length - 1) const Divider(),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: (iconColor ?? colorScheme.primary).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor ?? colorScheme.primary),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: colorScheme.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }
}
