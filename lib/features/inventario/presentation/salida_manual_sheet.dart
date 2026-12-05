import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/barcode_scanner_screen.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../productos/data/productos_repository.dart';
import '../data/inventario_repository.dart';
import '../domain/inventario_models.dart';

/// Abre el modal para registrar una salida manual de inventario desde un lote.
Future<bool?> showSalidaManualSheet(
  BuildContext context, {
  LoteModel? initialLote,
  InventarioRepository? inventarioRepo,
  ProductosRepository? productosRepo,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SalidaManualSheet(
      inventarioRepo: inventarioRepo ?? InventarioRepository(),
      productosRepo: productosRepo ?? ProductosRepository(),
      actorUserId: actorUserId,
      initialLote: initialLote,
    ),
  );
}

class _SalidaManualSheet extends StatefulWidget {
  const _SalidaManualSheet({
    required this.inventarioRepo,
    required this.productosRepo,
    required this.actorUserId,
    this.initialLote,
  });

  final InventarioRepository inventarioRepo;
  final ProductosRepository productosRepo;
  final int actorUserId;
  final LoteModel? initialLote;

  @override
  State<_SalidaManualSheet> createState() => _SalidaManualSheetState();
}

class _SalidaManualSheetState extends State<_SalidaManualSheet> {
  final _formKey = GlobalKey<FormState>();
  final _cantidadCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();

  List<LoteModel> _lotesDisponibles = const [];
  LoteModel? _selectedLote;
  String _motivo = MotivosMovimiento.mermaVencimiento;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cantidadCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final lotes = await widget.inventarioRepo.listLotes(soloConStock: true);
      if (!mounted) return;
      LoteModel? initial;
      if (widget.initialLote != null) {
        final match = lotes.where((l) => l.id == widget.initialLote!.id);
        initial = match.isNotEmpty ? match.first : null;
      }
      setState(() {
        _lotesDisponibles = lotes;
        _selectedLote = initial ?? (lotes.isNotEmpty ? lotes.first : null);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar lotes disponibles: $e';
        _loading = false;
      });
    }
  }

  Future<void> _scanProductLote() async {
    final code = await openBarcodeScanner(
      context,
      title: 'Escanear producto para salida',
    );
    if (code == null || !mounted) return;

    final product = await widget.productosRepo.findByBarcode(code);
    if (!mounted) return;
    if (product == null) {
      setState(() => _error = 'No existe un producto con el código "$code".');
      return;
    }

    final matchingLotes = _lotesDisponibles
        .where((l) => l.productoId == product.id)
        .toList();
    if (matchingLotes.isEmpty) {
      setState(
        () => _error =
            'El producto "${product.nombre}" no tiene lotes con stock disponible.',
      );
      return;
    }

    setState(() {
      _selectedLote = matchingLotes.first;
      _error = null;
    });
  }

  double? _parseDouble(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _selectedLote == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.inventarioRepo.registrarSalidaManual(
        actorUserId: widget.actorUserId,
        loteId: _selectedLote!.id,
        cantidad: _parseDouble(_cantidadCtrl.text) ?? 0,
        motivo: _motivo,
        observaciones: _obsCtrl.text,
      );
      if (!mounted) return;
      context.read<DataRefreshNotifier>().notifyInventoryChanged();
      Navigator.of(context).pop(true);
    } on InventarioException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al registrar salida: $e';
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
      child: _loading
          ? const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator()),
            )
          : SingleChildScrollView(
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
                            'Registrar salida manual',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(false),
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
                    if (_lotesDisponibles.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'No existen lotes con stock disponible para registrar salidas.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              initialValue: _selectedLote?.id,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Lote con stock *',
                              ),
                              items: _lotesDisponibles
                                  .map(
                                    (l) => DropdownMenuItem<int>(
                                      value: l.id,
                                      child: Text(
                                        '${l.productoNombre} • ${l.codigoLote} (Disp: ${_formatQty(l.cantidadDisponible)})',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (id) {
                                if (id == null) return;
                                setState(() {
                                  _selectedLote = _lotesDisponibles.firstWhere(
                                    (l) => l.id == id,
                                  );
                                });
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 54,
                            child: FilledButton.tonal(
                              onPressed: _scanProductLote,
                              child: const Icon(Icons.qr_code_scanner_rounded),
                            ),
                          ),
                        ],
                      ),
                      if (_selectedLote != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Disponible: ${_formatQty(_selectedLote!.cantidadDisponible)}'
                          '${_selectedLote!.fechaVencimiento != null ? ' • Vence: ${MoonveFormatters.date(_selectedLote!.fechaVencimiento!)}' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _cantidadCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Cantidad a retirar *',
                              ),
                              validator: (v) {
                                final qty = _parseDouble(v ?? '');
                                if (qty == null || qty <= 0) {
                                  return 'Debe ser > 0';
                                }
                                if (_selectedLote != null &&
                                    qty > _selectedLote!.cantidadDisponible) {
                                  return 'Máx: ${_formatQty(_selectedLote!.cantidadDisponible)}';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _motivo,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Motivo *',
                              ),
                              items: MotivosMovimiento
                                  .etiquetasSalidaManual
                                  .entries
                                  .map(
                                    (e) => DropdownMenuItem<String>(
                                      value: e.key,
                                      child: Text(
                                        e.value,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (value) {
                                if (value != null) {
                                  setState(() => _motivo = value);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _obsCtrl,
                        maxLines: 2,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Observaciones / detalle',
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: colorScheme.error,
                          foregroundColor: colorScheme.onError,
                        ),
                        onPressed: _saving ? null : _save,
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        label: const Text('Confirmar salida de stock'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
