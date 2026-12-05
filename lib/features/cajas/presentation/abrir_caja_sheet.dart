import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/services/data_refresh_notifier.dart';
import '../../auth/presentation/auth_provider.dart';
import '../data/cajas_repository.dart';
import '../domain/caja_models.dart';

/// Abre el modal reutilizable de Apertura de Caja (usable desde Control de Cajas y Ventas).
Future<CajaModel?> showAbrirCajaSheet(
  BuildContext context, {
  CajasRepository? repository,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<CajaModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AbrirCajaSheet(
      repository: repository ?? CajasRepository(),
      actorUserId: actorUserId,
    ),
  );
}

class _AbrirCajaSheet extends StatefulWidget {
  const _AbrirCajaSheet({
    required this.repository,
    required this.actorUserId,
  });

  final CajasRepository repository;
  final int actorUserId;

  @override
  State<_AbrirCajaSheet> createState() => _AbrirCajaSheetState();
}

class _AbrirCajaSheetState extends State<_AbrirCajaSheet> {
  final _formKey = GlobalKey<FormState>();
  final _montoCtrl = TextEditingController(text: '0.00');
  final _obsCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _montoCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  double? _parseDouble(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final caja = await widget.repository.abrirCaja(
        actorUserId: widget.actorUserId,
        montoAperturaEfectivo: _parseDouble(_montoCtrl.text) ?? 0,
        observaciones: _obsCtrl.text,
      );
      if (!mounted) return;
      context.read<DataRefreshNotifier>().notifyCajaChanged();
      Navigator.of(context).pop(caja);
    } on CajasException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al abrir caja: $e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Abrir caja',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Ingresa el efectivo inicial disponible en caja para comenzar a registrar ventas.',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _montoCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Monto inicial en efectivo (Bs) *',
                  prefixText: 'Bs ',
                  prefixIcon: Icon(Icons.payments_outlined),
                ),
                validator: (v) {
                  final parsed = _parseDouble(v ?? '');
                  if (parsed == null || parsed < 0) {
                    return 'Ingresa un monto válido (>= 0)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _obsCtrl,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Observaciones de apertura (opcional)',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _saving ? null : _submit,
                icon: const Icon(Icons.lock_open_rounded),
                label: const Text('Confirmar apertura de caja'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
