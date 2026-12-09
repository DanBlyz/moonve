import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/presentation/auth_provider.dart';
import '../data/catalogos_repository.dart';
import '../domain/catalogos_models.dart';
import 'migracion_screen.dart';

/// Pantalla de Configuración Local de Tienda (`configuracion_app`).
class ConfiguracionTiendaScreen extends StatefulWidget {
  const ConfiguracionTiendaScreen({super.key, this.repository});

  final CatalogosRepository? repository;

  @override
  State<ConfiguracionTiendaScreen> createState() =>
      _ConfiguracionTiendaScreenState();
}

class _ConfiguracionTiendaScreenState extends State<ConfiguracionTiendaScreen> {
  late final CatalogosRepository _repo;
  final _formKey = GlobalKey<FormState>();
  final _prefijoCtrl = TextEditingController();
  final _diasAlertaCtrl = TextEditingController();

  ConfiguracionAppModel? _config;
  List<SucursalModel> _sucursales = const [];
  int? _sucursalActivaId;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? CatalogosRepository();
    _load();
  }

  @override
  void dispose() {
    _prefijoCtrl.dispose();
    _diasAlertaCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.getConfiguracion(),
        _repo.listSucursales(),
      ]);
      if (!mounted) return;
      final config = results[0] as ConfiguracionAppModel;
      final sucursales = results[1] as List<SucursalModel>;
      _prefijoCtrl.text = config.prefijoRecibo;
      _diasAlertaCtrl.text = config.diasAlertaVencimiento.toString();
      setState(() {
        _config = config;
        _sucursales = sucursales;
        _sucursalActivaId = config.sucursalActivaId;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar configuración: $e';
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _sucursalActivaId == null) return;
    setState(() => _saving = true);
    try {
      final actorId = context.read<AuthProvider>().currentUser!.id;
      final updated = await _repo.updateConfiguracion(
        actorUserId: actorId,
        sucursalActivaId: _sucursalActivaId!,
        prefijoRecibo: _prefijoCtrl.text,
        diasAlertaVencimiento: int.parse(_diasAlertaCtrl.text.trim()),
      );
      if (!mounted) return;
      setState(() {
        _config = updated;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configuración de tienda actualizada.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on CatalogosException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Configuración de Tienda')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Parámetros operativos',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int>(
                            initialValue: _sucursalActivaId,
                            decoration: const InputDecoration(
                              labelText: 'Sucursal activa *',
                              prefixIcon: Icon(Icons.store_rounded),
                            ),
                            items: _sucursales
                                .map(
                                  (s) => DropdownMenuItem<int>(
                                    value: s.id,
                                    child: Text(s.nombre),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) =>
                                setState(() => _sucursalActivaId = value),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _prefijoCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Prefijo de recibo automático *',
                              helperText: 'Ej. REC- → REC-000001',
                              prefixIcon: Icon(Icons.receipt_long_rounded),
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Obligatorio'
                                : null,
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _diasAlertaCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Días de alerta de vencimiento (FEFO) *',
                              helperText:
                                  'Lotes que venzan dentro de este plazo mostrarán alerta.',
                              prefixIcon: Icon(Icons.event_available_rounded),
                            ),
                            validator: (v) {
                              final parsed = int.tryParse(v?.trim() ?? '');
                              if (parsed == null || parsed < 1 || parsed > 365) {
                                return 'Ingresa un número entre 1 y 365';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text('Guardar configuración'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Parámetros fijos del sistema',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 12),
                        _ReadOnlyRow(
                          label: 'Moneda local',
                          value: '${_config?.monedaSimbolo ?? 'Bs'} (Bolivianos)',
                        ),
                        const Divider(height: 20),
                        _ReadOnlyRow(
                          label: 'Estrategia de descuento de lotes',
                          value: '${_config?.estrategiaLotes ?? 'FEFO'} (Primero en vencer)',
                        ),
                        const Divider(height: 20),
                        _ReadOnlyRow(
                          label: 'Último correlativo emitido',
                          value:
                              '${_config?.prefijoRecibo ?? 'REC-'}${(_config?.ultimoNumeroRecibo ?? 0).toString().padLeft(6, '0')}',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.sync_alt_rounded,
                      color: colorScheme.primary,
                    ),
                    title: const Text(
                      'Migrar / Cargar Migración',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      'Exportar o importar toda la base de datos a otro celular',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const MigracionScreen(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }
}
