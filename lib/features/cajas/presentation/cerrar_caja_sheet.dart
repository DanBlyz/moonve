import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/auth_provider.dart';
import '../data/cajas_repository.dart';
import '../domain/caja_models.dart';

/// Abre el modal de cierre de caja con desglose completo y arqueo en vivo.
Future<CajaModel?> showCerrarCajaSheet(
  BuildContext context, {
  required CajaModel caja,
  CajasRepository? repository,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<CajaModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CerrarCajaSheet(
      repository: repository ?? CajasRepository(),
      actorUserId: actorUserId,
      caja: caja,
    ),
  );
}

class _CerrarCajaSheet extends StatefulWidget {
  const _CerrarCajaSheet({
    required this.repository,
    required this.actorUserId,
    required this.caja,
  });

  final CajasRepository repository;
  final int actorUserId;
  final CajaModel caja;

  @override
  State<_CerrarCajaSheet> createState() => _CerrarCajaSheetState();
}

class _CerrarCajaSheetState extends State<_CerrarCajaSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _realEfectivoCtrl;
  final _obsCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _realEfectivoCtrl = TextEditingController(
      text: widget.caja.montoCierreEfectivoEsperado.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _realEfectivoCtrl.dispose();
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
      final closed = await widget.repository.cerrarCaja(
        actorUserId: widget.actorUserId,
        cajaId: widget.caja.id,
        montoCierreRealEfectivo: _parseDouble(_realEfectivoCtrl.text) ?? 0,
        observaciones: _obsCtrl.text,
      );
      if (!mounted) return;
      context.read<DataRefreshNotifier>().notifyCajaChanged();
      Navigator.of(context).pop(closed);
    } on CajasException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al cerrar caja: $e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;
    final c = widget.caja;

    final realEfectivo = _parseDouble(_realEfectivoCtrl.text) ?? 0;
    final diferencia = MoonveFormatters.roundMoney(
      realEfectivo - c.montoCierreEfectivoEsperado,
    );

    final (diffLabel, diffColor, diffBg) = diferencia.abs() < 0.005
        ? ('Cuadre exacto (Bs 0.00)', semantic.success, semantic.successContainer)
        : diferencia > 0
        ? (
            'Sobrante: +${MoonveFormatters.money(diferencia)}',
            semantic.info,
            semantic.infoContainer,
          )
        : (
            'Faltante: ${MoonveFormatters.money(diferencia)}',
            semantic.danger,
            semantic.dangerContainer,
          );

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
                      'Cierre de caja #${c.id}',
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
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      _SummaryLine(
                        label: 'Apertura en efectivo',
                        value: MoonveFormatters.money(c.montoAperturaEfectivo),
                      ),
                      _SummaryLine(
                        label: 'Ventas Efectivo',
                        value: MoonveFormatters.money(c.totalEfectivo),
                      ),
                      _SummaryLine(
                        label: 'Ventas QR',
                        value: MoonveFormatters.money(c.totalQr),
                      ),
                      _SummaryLine(
                        label: 'Ventas Transferencia',
                        value: MoonveFormatters.money(c.totalTransferencia),
                      ),
                      if (c.totalIngresosManuales > 0)
                        _SummaryLine(
                          label: 'Ingresos manuales',
                          value:
                              '+${MoonveFormatters.money(c.totalIngresosManuales)}',
                          valueColor: semantic.success,
                        ),
                      if (c.totalEgresosManuales > 0)
                        _SummaryLine(
                          label: 'Egresos manuales',
                          value:
                              '-${MoonveFormatters.money(c.totalEgresosManuales)}',
                          valueColor: semantic.danger,
                        ),
                      const Divider(height: 18),
                      _SummaryLine(
                        label: 'Efectivo esperado en caja',
                        value: MoonveFormatters.money(
                          c.montoCierreEfectivoEsperado,
                        ),
                        bold: true,
                      ),
                      _SummaryLine(
                        label: 'Monto cierre total esperado',
                        value: MoonveFormatters.money(c.montoCierreTotalEsperado),
                        bold: true,
                        valueColor: colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _realEfectivoCtrl,
                onChanged: (_) => setState(() {}),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Efectivo físico contado (Bs) *',
                  prefixText: 'Bs ',
                  prefixIcon: Icon(Icons.calculate_outlined),
                ),
                validator: (v) {
                  final parsed = _parseDouble(v ?? '');
                  if (parsed == null || parsed < 0) {
                    return 'Ingresa un monto válido (>= 0)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: diffBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  diffLabel,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: diffColor,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _obsCtrl,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Observaciones de cierre (opcional)',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colorScheme.error,
                  foregroundColor: colorScheme.onError,
                ),
                onPressed: _saving ? null : _submit,
                icon: const Icon(Icons.lock_rounded),
                label: const Text('Confirmar cierre de caja'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}
