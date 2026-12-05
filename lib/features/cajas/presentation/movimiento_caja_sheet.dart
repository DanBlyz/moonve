import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/services/data_refresh_notifier.dart';
import '../../auth/presentation/auth_provider.dart';
import '../data/cajas_repository.dart';
import '../domain/caja_models.dart';

/// Abre el modal para registrar un ingreso o egreso manual en `movimientos_caja`.
Future<CajaModel?> showMovimientoCajaSheet(
  BuildContext context, {
  required int cajaId,
  CajasRepository? repository,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<CajaModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MovimientoCajaSheet(
      repository: repository ?? CajasRepository(),
      actorUserId: actorUserId,
      cajaId: cajaId,
    ),
  );
}

class _MovimientoCajaSheet extends StatefulWidget {
  const _MovimientoCajaSheet({
    required this.repository,
    required this.actorUserId,
    required this.cajaId,
  });

  final CajasRepository repository;
  final int actorUserId;
  final int cajaId;

  @override
  State<_MovimientoCajaSheet> createState() => _MovimientoCajaSheetState();
}

class _MovimientoCajaSheetState extends State<_MovimientoCajaSheet> {
  final _formKey = GlobalKey<FormState>();
  final _montoCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  String _tipo = TiposMovimientoCaja.egreso;
  String _metodoPago = MetodosPago.efectivo;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _montoCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  double? _parseDouble(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final caja = await widget.repository.registrarMovimientoManual(
        actorUserId: widget.actorUserId,
        cajaId: widget.cajaId,
        tipo: _tipo,
        metodoPago: _metodoPago,
        monto: _parseDouble(_montoCtrl.text) ?? 0,
        descripcion: _descCtrl.text,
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
        _error = 'Error al registrar movimiento: $e';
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
                      'Movimiento manual de caja',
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
              const SizedBox(height: 12),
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
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: TiposMovimientoCaja.egreso,
                    label: Text('Egreso / Gasto'),
                    icon: Icon(Icons.arrow_upward_rounded),
                  ),
                  ButtonSegment(
                    value: TiposMovimientoCaja.ingreso,
                    label: Text('Ingreso'),
                    icon: Icon(Icons.arrow_downward_rounded),
                  ),
                ],
                selected: {_tipo},
                onSelectionChanged: (set) => setState(() => _tipo = set.first),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _metodoPago,
                decoration: const InputDecoration(
                  labelText: 'Método de pago *',
                  prefixIcon: Icon(Icons.account_balance_wallet_outlined),
                ),
                items: MetodosPago.individuales
                    .map(
                      (m) => DropdownMenuItem<String>(
                        value: m,
                        child: Text(MetodosPago.label(m)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _metodoPago = v);
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _montoCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Monto (Bs) *',
                  prefixText: 'Bs ',
                ),
                validator: (v) {
                  final parsed = _parseDouble(v ?? '');
                  if (parsed == null || parsed <= 0) {
                    return 'Ingresa un monto > 0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descCtrl,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Descripción *',
                  hintText: 'Ej. Compra de bolsas, cambio/sencillo, pago proveedor',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'La descripción es obligatoria'
                    : null,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: const Text('Registrar movimiento'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
