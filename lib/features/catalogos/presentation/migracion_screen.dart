import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/database/db_tables.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/services/migracion_service.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/auth_provider.dart';

/// Pantalla dedicada para **Migrar** (exportar) y **Cargar Migración** (importar)
/// toda la base de datos SQLite de Moonve entre dispositivos (`ADR-011`).
///
/// Accesible por cualquier usuario autenticado.
class MigracionScreen extends StatefulWidget {
  const MigracionScreen({super.key, this.migracionService});

  final MigracionService? migracionService;

  @override
  State<MigracionScreen> createState() => _MigracionScreenState();
}

class _MigracionScreenState extends State<MigracionScreen> {
  late final MigracionService _service;
  bool _exporting = false;
  bool _importing = false;
  MigracionResumen? _ultimoExport;

  @override
  void initState() {
    super.initState();
    _service = widget.migracionService ?? MigracionService();
  }

  Future<void> _onMigrar() async {
    if (_exporting || _importing) return;
    setState(() => _exporting = true);

    try {
      final username =
          context.read<AuthProvider>().currentUser?.nombreUsuario ?? 'usuario';
      final resumen = await _service.exportarYCompartir(
        exportedByUsername: username,
      );
      if (!mounted) return;
      setState(() => _ultimoExport = resumen);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Migración lista (${resumen.totalRegistros} registros en ${resumen.fileName}).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on MigracionException catch (e) {
      if (!mounted) return;
      _showSnack(e.message);
    } catch (e) {
      if (!mounted) return;
      _showSnack('Error al generar migración: $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _onCargarMigracion() async {
    if (_exporting || _importing) return;
    setState(() => _importing = true);

    try {
      final picked = await _service.seleccionarArchivoMigracion();
      if (picked == null || !mounted) {
        if (mounted) setState(() => _importing = false);
        return;
      }

      // 1. Inspeccionar y validar antes de confirmar reemplazo.
      final preview = _service.inspeccionarBackupBytes(
        bytes: picked.bytes,
        fileName: picked.fileName,
      );
      if (!mounted) return;

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final cs = Theme.of(dialogContext).colorScheme;
          return AlertDialog(
            title: const Text('Confirmar Cargar Migración'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Archivo: ${preview.fileName}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Exportado: ${MoonveFormatters.dateTime(preview.exportedAt)} (@${preview.exportedBy})',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  _PreviewRow(
                    'Productos',
                    preview.conteosPorTabla[DbTables.productos] ?? 0,
                  ),
                  _PreviewRow(
                    'Lotes',
                    preview.conteosPorTabla[DbTables.lotes] ?? 0,
                  ),
                  _PreviewRow(
                    'Ventas',
                    preview.conteosPorTabla[DbTables.ventas] ?? 0,
                  ),
                  _PreviewRow(
                    'Cajas',
                    preview.conteosPorTabla[DbTables.cajas] ?? 0,
                  ),
                  _PreviewRow(
                    'Clientes',
                    preview.conteosPorTabla[DbTables.clientes] ?? 0,
                  ),
                  _PreviewRow(
                    'Usuarios',
                    preview.conteosPorTabla[DbTables.usuarios] ?? 0,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.errorContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Atención: Esta acción reemplazará todos los datos actuales de este dispositivo y cerrará tu sesión para iniciar con la información migrada.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onErrorContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Cargar migración'),
              ),
            ],
          );
        },
      );

      if (confirmed != true || !mounted) {
        if (mounted) setState(() => _importing = false);
        return;
      }

      // 2. Restauración atómica en SQLite.
      final imported = await _service.importarDesdeBytes(
        bytes: picked.bytes,
        fileName: picked.fileName,
      );
      if (!mounted) return;

      final refresh = context.read<DataRefreshNotifier>();
      refresh.notifyInventoryChanged();
      refresh.notifyCajaChanged();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Migración cargada (${imported.totalRegistros} registros). Inicia sesión con tus datos restaurados.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );

      // 3. Cerrar sesión limpiamente para recargar usuarios/permisos migrados.
      Navigator.of(context).popUntil((route) => route.isFirst);
      await context.read<AuthProvider>().clearBiometricAndLogout();
    } on MigracionException catch (e) {
      if (!mounted) return;
      _showSnack(e.message);
      setState(() => _importing = false);
    } catch (e) {
      if (!mounted) return;
      _showSnack('Error al cargar migración: $e');
      setState(() => _importing = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Migración de Datos')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.upload_file_rounded,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Migrar (Exportar)',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Genera un archivo con toda tu tienda para enviarlo a otro celular.',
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
                  const SizedBox(height: 14),
                  Text(
                    'Incluye las 13 tablas completas: usuarios, sucursales, clientes, marcas-proveedores, categorías, productos, lotes, movimientos, cajas, movimientos de caja, ventas, detalle de ventas y configuración.',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: (_exporting || _importing) ? null : _onMigrar,
                    icon: _exporting
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : const Icon(Icons.ios_share_rounded),
                    label: const Text('Migrar'),
                  ),
                  if (_ultimoExport != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: semantic.successContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Última exportación: ${_ultimoExport!.fileName} '
                        '(${_ultimoExport!.totalRegistros} registros).',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: semantic.success,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: semantic.infoContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.download_for_offline_rounded,
                          color: semantic.info,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cargar Migración (Importar)',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Selecciona el archivo .json recibido desde tu otro celular.',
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
                  const SizedBox(height: 14),
                  Text(
                    'Puedes transferir el archivo entre celulares usando Quick Share / Nearby Share, Bluetooth, cable USB, WhatsApp o Google Drive. Moonve valida el archivo antes de reemplazar los datos.',
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: (_exporting || _importing)
                        ? null
                        : _onCargarMigracion,
                    icon: _importing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.file_open_rounded),
                    label: const Text('Cargar Migración'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow(this.label, this.count);

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text('$count', style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
