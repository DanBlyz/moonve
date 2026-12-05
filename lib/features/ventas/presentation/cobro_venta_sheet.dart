import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../cajas/domain/caja_models.dart';
import '../../catalogos/data/catalogos_repository.dart';
import '../../catalogos/domain/catalogos_models.dart';
import '../../catalogos/presentation/clientes_screen.dart';
import '../../inventario/data/inventario_repository.dart';
import '../data/ventas_repository.dart';
import '../domain/venta_models.dart';

/// Abre el modal de cobro con soporte de Pago Simple o Pago Mixto (`ADR-007`).
Future<VentaCompletaModel?> showCobroVentaSheet(
  BuildContext context, {
  required List<CartItemModel> items,
  required double subtotal,
  required double descuentoGlobal,
  required double total,
  VentasRepository? ventasRepo,
  CatalogosRepository? catalogosRepo,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<VentaCompletaModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CobroVentaSheet(
      items: items,
      subtotal: subtotal,
      descuentoGlobal: descuentoGlobal,
      total: total,
      actorUserId: actorUserId,
      ventasRepo: ventasRepo ?? VentasRepository(),
      catalogosRepo: catalogosRepo ?? CatalogosRepository(),
    ),
  );
}

class _CobroVentaSheet extends StatefulWidget {
  const _CobroVentaSheet({
    required this.items,
    required this.subtotal,
    required this.descuentoGlobal,
    required this.total,
    required this.actorUserId,
    required this.ventasRepo,
    required this.catalogosRepo,
  });

  final List<CartItemModel> items;
  final double subtotal;
  final double descuentoGlobal;
  final double total;
  final int actorUserId;
  final VentasRepository ventasRepo;
  final CatalogosRepository catalogosRepo;

  @override
  State<_CobroVentaSheet> createState() => _CobroVentaSheetState();
}

class _CobroVentaSheetState extends State<_CobroVentaSheet> {
  final _efectivoCtrl = TextEditingController();
  final _qrCtrl = TextEditingController();
  final _transfCtrl = TextEditingController();
  final _recibidoCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();

  List<ClienteModel> _clientes = const [];
  int _clienteId = 1;
  bool _esPagoMixto = false;
  String _metodoSimple = MetodosPago.efectivo;
  bool _loadingClientes = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _efectivoCtrl.text = widget.total.toStringAsFixed(2);
    _qrCtrl.text = '0.00';
    _transfCtrl.text = '0.00';
    _recibidoCtrl.text = widget.total.toStringAsFixed(2);
    _loadClientes();
  }

  @override
  void dispose() {
    _efectivoCtrl.dispose();
    _qrCtrl.dispose();
    _transfCtrl.dispose();
    _recibidoCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadClientes() async {
    try {
      final list = await widget.catalogosRepo.listClientes();
      if (!mounted) return;
      setState(() {
        _clientes = list;
        if (list.isNotEmpty && !list.any((c) => c.id == _clienteId)) {
          _clienteId = list.first.id;
        }
        _loadingClientes = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingClientes = false);
    }
  }

  Future<void> _quickCreateCliente() async {
    final created = await showClienteFormSheet(
      context,
      repository: widget.catalogosRepo,
    );
    if (created != null && mounted) {
      await _loadClientes();
      if (!mounted) return;
      setState(() => _clienteId = created.id);
    }
  }

  double _parse(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0;

  double get _montoEfectivo => _esPagoMixto
      ? MoonveFormatters.roundMoney(_parse(_efectivoCtrl.text))
      : (_metodoSimple == MetodosPago.efectivo ? widget.total : 0);

  double get _montoQr => _esPagoMixto
      ? MoonveFormatters.roundMoney(_parse(_qrCtrl.text))
      : (_metodoSimple == MetodosPago.qr ? widget.total : 0);

  double get _montoTransf => _esPagoMixto
      ? MoonveFormatters.roundMoney(_parse(_transfCtrl.text))
      : (_metodoSimple == MetodosPago.transferencia ? widget.total : 0);

  double get _sumaMixta =>
      MoonveFormatters.roundMoney(_montoEfectivo + _montoQr + _montoTransf);

  double get _pendienteCubrir =>
      MoonveFormatters.roundMoney(widget.total - _sumaMixta);

  void _aplicarRestoEn(TextEditingController target) {
    final actual = _parse(target.text);
    final nuevo = MoonveFormatters.roundMoney(actual + _pendienteCubrir);
    if (nuevo < 0) return;
    setState(() {
      target.text = nuevo.toStringAsFixed(2);
      if (target == _efectivoCtrl) {
        _recibidoCtrl.text = nuevo.toStringAsFixed(2);
      }
      _error = null;
    });
  }

  Future<void> _confirmarVenta() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    final efec = _montoEfectivo;
    final qr = _montoQr;
    final transf = _montoTransf;
    final double? recibido = efec > 0 ? _parse(_recibidoCtrl.text) : null;

    try {
      final result = await widget.ventasRepo.registrarVenta(
        actorUserId: widget.actorUserId,
        items: widget.items
            .map(
              (item) => VentaItemInput(
                productoId: item.producto.id,
                cantidad: item.cantidad,
              ),
            )
            .toList(),
        clienteId: _clienteId,
        descuentoGlobal: widget.descuentoGlobal,
        montoEfectivo: efec,
        montoQr: qr,
        montoTransferencia: transf,
        montoRecibidoEfectivo: recibido,
        observaciones: _obsCtrl.text,
      );

      if (!mounted) return;
      final refresh = context.read<DataRefreshNotifier>();
      refresh.notifyInventoryChanged();
      refresh.notifyCajaChanged();
      Navigator.of(context).pop(result);
    } on VentasException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } on InventarioException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al registrar venta: $e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    final efec = _montoEfectivo;
    final recibido = _parse(_recibidoCtrl.text);
    final vuelto = MoonveFormatters.roundMoney(recibido - efec);
    final cubiertoExacto = _pendienteCubrir.abs() < 0.005;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Cobrar venta',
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
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Subtotal: ${MoonveFormatters.money(widget.subtotal)}'
                          '${widget.descuentoGlobal > 0 ? ' • Desc: -${MoonveFormatters.money(widget.descuentoGlobal)}' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Total a cobrar',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    MoonveFormatters.money(widget.total),
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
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
            if (!_loadingClientes) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _clientes.any((c) => c.id == _clienteId)
                          ? _clienteId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Cliente',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                      items: _clientes
                          .map(
                            (c) => DropdownMenuItem<int>(
                              value: c.id,
                              child: Text(
                                c.nombreCompleto,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _clienteId = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 54,
                    child: OutlinedButton(
                      onPressed: _quickCreateCliente,
                      child: const Icon(Icons.person_add_alt_1_rounded),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('Pago simple'),
                  icon: Icon(Icons.payments_outlined),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('Pago mixto'),
                  icon: Icon(Icons.call_split_rounded),
                ),
              ],
              selected: {_esPagoMixto},
              onSelectionChanged: (set) {
                setState(() {
                  _esPagoMixto = set.first;
                  _error = null;
                  if (_esPagoMixto) {
                    _efectivoCtrl.text = _metodoSimple == MetodosPago.efectivo
                        ? widget.total.toStringAsFixed(2)
                        : '0.00';
                    _qrCtrl.text = _metodoSimple == MetodosPago.qr
                        ? widget.total.toStringAsFixed(2)
                        : '0.00';
                    _transfCtrl.text =
                        _metodoSimple == MetodosPago.transferencia
                        ? widget.total.toStringAsFixed(2)
                        : '0.00';
                  }
                  if (_montoEfectivo > 0) {
                    _recibidoCtrl.text = _montoEfectivo.toStringAsFixed(2);
                  }
                });
              },
            ),
            const SizedBox(height: 14),
            if (!_esPagoMixto)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: MetodosPago.individuales.map((metodo) {
                  final selected = _metodoSimple == metodo;
                  return ChoiceChip(
                    label: Text(MetodosPago.label(metodo)),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _metodoSimple = metodo;
                        if (metodo == MetodosPago.efectivo) {
                          _recibidoCtrl.text = widget.total.toStringAsFixed(2);
                        }
                        _error = null;
                      });
                    },
                  );
                }).toList(),
              )
            else ...[
              _MixtoAmountRow(
                label: 'Efectivo (Bs)',
                controller: _efectivoCtrl,
                onChanged: (_) => setState(() {
                  _recibidoCtrl.text = _montoEfectivo.toStringAsFixed(2);
                  _error = null;
                }),
                onFillRest: () => _aplicarRestoEn(_efectivoCtrl),
              ),
              const SizedBox(height: 10),
              _MixtoAmountRow(
                label: 'QR (Bs)',
                controller: _qrCtrl,
                onChanged: (_) => setState(() => _error = null),
                onFillRest: () => _aplicarRestoEn(_qrCtrl),
              ),
              const SizedBox(height: 10),
              _MixtoAmountRow(
                label: 'Transferencia (Bs)',
                controller: _transfCtrl,
                onChanged: (_) => setState(() => _error = null),
                onFillRest: () => _aplicarRestoEn(_transfCtrl),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: cubiertoExacto
                      ? semantic.successContainer
                      : semantic.warningContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  cubiertoExacto
                      ? 'Total cubierto exactamente (${MoonveFormatters.money(_sumaMixta)})'
                      : _pendienteCubrir > 0
                      ? 'Falta cubrir: ${MoonveFormatters.money(_pendienteCubrir)}'
                      : 'Excede el total por: ${MoonveFormatters.money(_pendienteCubrir.abs())}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: cubiertoExacto ? semantic.success : semantic.warning,
                  ),
                ),
              ),
            ],
            if (efec > 0) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _recibidoCtrl,
                onChanged: (_) => setState(() => _error = null),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText:
                      'Efectivo recibido del cliente (para ${MoonveFormatters.money(efec)})',
                  prefixText: 'Bs ',
                  prefixIcon: const Icon(Icons.payments_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Cambio / Vuelto:',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    vuelto >= 0
                        ? MoonveFormatters.money(vuelto)
                        : 'Faltan ${MoonveFormatters.money(vuelto.abs())}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: vuelto >= 0 ? semantic.success : semantic.danger,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _obsCtrl,
              decoration: const InputDecoration(
                labelText: 'Observaciones (opcional)',
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: (_saving || !cubiertoExacto || (efec > 0 && vuelto < 0))
                  ? null
                  : _confirmarVenta,
              icon: _saving
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onPrimary,
                      ),
                    )
                  : const Icon(Icons.check_circle_rounded),
              label: Text(
                'Confirmar venta (${MoonveFormatters.money(widget.total)})',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MixtoAmountRow extends StatelessWidget {
  const _MixtoAmountRow({
    required this.label,
    required this.controller,
    required this.onChanged,
    required this.onFillRest,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onFillRest;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: label,
              prefixText: 'Bs ',
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: onFillRest,
          child: const Text('Resto'),
        ),
      ],
    );
  }
}
