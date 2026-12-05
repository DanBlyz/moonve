import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/barcode_scanner_screen.dart';
import '../../productos/data/productos_repository.dart';
import '../../productos/domain/producto_model.dart';
import '../../productos/presentation/producto_form_sheet.dart';
import '../data/inventario_repository.dart';
import '../domain/inventario_models.dart';
import 'ingreso_lote_sheet.dart';
import 'movimientos_screen.dart';
import 'salida_manual_sheet.dart';

enum _LotesFiltro { conStock, porVencer, todos }

/// Pantalla principal de la pestaña 2 (`Ingresos`): registro de lotes FEFO
/// con escáner + respaldo manual, control de vencimientos y salidas manuales.
class IngresosScreen extends StatefulWidget {
  const IngresosScreen({
    super.key,
    this.inventarioRepo,
    this.productosRepo,
  });

  final InventarioRepository? inventarioRepo;
  final ProductosRepository? productosRepo;

  @override
  State<IngresosScreen> createState() => _IngresosScreenState();
}

class _IngresosScreenState extends State<IngresosScreen> {
  late final InventarioRepository _inventarioRepo;
  late final ProductosRepository _productosRepo;
  final _searchCtrl = TextEditingController();

  List<LoteModel> _lotes = const [];
  _LotesFiltro _filtro = _LotesFiltro.conStock;
  int _diasAlerta = 30;
  int _lastInventoryVersion = -1;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _inventarioRepo = widget.inventarioRepo ?? InventarioRepository();
    _productosRepo = widget.productosRepo ?? ProductosRepository();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final version = context.watch<DataRefreshNotifier>().inventoryVersion;
    if (_lastInventoryVersion != -1 && _lastInventoryVersion != version) {
      _load();
    }
    _lastInventoryVersion = version;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final diasAlerta = await _inventarioRepo.getDiasAlertaVencimiento();
      final lotes = await _inventarioRepo.listLotes(
        query: _searchCtrl.text,
        soloConStock: _filtro != _LotesFiltro.todos,
        soloPorVencerOVencidos: _filtro == _LotesFiltro.porVencer,
        diasAlerta: diasAlerta,
      );
      if (!mounted) return;
      setState(() {
        _diasAlerta = diasAlerta;
        _lotes = lotes;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar lotes: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openIngresoForm({ProductoModel? initialProduct}) async {
    final saved = await showIngresoLoteSheet(
      context,
      initialProduct: initialProduct,
      inventarioRepo: _inventarioRepo,
      productosRepo: _productosRepo,
    );
    if (saved != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Lote ${saved.codigoLote} registrado. Precios y stock actualizados.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    }
  }

  Future<void> _scanToIngresar() async {
    final code = await openBarcodeScanner(
      context,
      title: 'Escanear producto para ingreso',
    );
    if (code == null || !mounted) return;

    final product = await _productosRepo.findByBarcode(code);
    if (!mounted) return;

    if (product != null) {
      await _openIngresoForm(initialProduct: product);
      return;
    }

    final shouldCreate = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Producto no encontrado'),
        content: Text(
          'No existe un producto con el código "$code".\n\n'
          '¿Deseas crearlo ahora y luego registrar su lote?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Crear producto'),
          ),
        ],
      ),
    );
    if (shouldCreate == true && mounted) {
      final created = await showProductoFormSheet(
        context,
        productosRepo: _productosRepo,
        initialBarcode: code,
      );
      if (created != null && mounted) {
        context.read<DataRefreshNotifier>().notifyInventoryChanged();
        await _openIngresoForm(initialProduct: created);
      }
    }
  }

  Future<void> _openSalidaManual({LoteModel? lote}) async {
    final saved = await showSalidaManualSheet(
      context,
      initialLote: lote,
      inventarioRepo: _inventarioRepo,
      productosRepo: _productosRepo,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Salida manual registrada en movimientos.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Registro de Ingresos'),
        actions: [
          IconButton(
            tooltip: 'Registrar salida manual',
            onPressed: () => _openSalidaManual(),
            icon: const Icon(Icons.remove_circle_outline_rounded),
          ),
          IconButton(
            tooltip: 'Historial de movimientos (Kardex)',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MovimientosScreen(inventarioRepo: _inventarioRepo),
              ),
            ),
            icon: const Icon(Icons.swap_vert_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openIngresoForm(),
        icon: const Icon(Icons.add_box_rounded),
        label: const Text('Nuevo ingreso'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: 'Buscar lote, producto o código...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                _load();
                              },
                              icon: const Icon(Icons.close_rounded),
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 54,
                  child: FilledButton.tonal(
                    onPressed: _scanToIngresar,
                    child: const Icon(Icons.qr_code_scanner_rounded),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                FilterChip(
                  label: const Text('Lotes con stock (FEFO)'),
                  selected: _filtro == _LotesFiltro.conStock,
                  onSelected: (_) {
                    setState(() => _filtro = _LotesFiltro.conStock);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    Icons.event_busy_rounded,
                    size: 16,
                    color: semantic.warning,
                  ),
                  label: Text('Por vencer / Vencidos ($_diasAlerta d)'),
                  selected: _filtro == _LotesFiltro.porVencer,
                  onSelected: (_) {
                    setState(() => _filtro = _LotesFiltro.porVencer);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Todos'),
                  selected: _filtro == _LotesFiltro.todos,
                  onSelected: (_) {
                    setState(() => _filtro = _LotesFiltro.todos);
                    _load();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _lotes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.inventory_rounded,
                            size: 56,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _filtro == _LotesFiltro.porVencer
                                ? 'Sin lotes por vencer o vencidos'
                                : 'No hay lotes registrados',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Escanea un producto o pulsa "Nuevo ingreso" para registrar mercadería por lote.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: _lotes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final lote = _lotes[index];
                        final estado = lote.estadoVencimiento(
                          diasAlerta: _diasAlerta,
                        );
                        final (badgeText, badgeColor, badgeBg) = switch (estado) {
                          EstadoVencimientoLote.vencido => (
                            'Vencido',
                            semantic.danger,
                            semantic.dangerContainer,
                          ),
                          EstadoVencimientoLote.porVencer => (
                            'Por vencer',
                            semantic.warning,
                            semantic.warningContainer,
                          ),
                          EstadoVencimientoLote.vigente => (
                            'Vigente',
                            semantic.success,
                            semantic.successContainer,
                          ),
                          EstadoVencimientoLote.sinVencimiento => (
                            'Sin venc.',
                            colorScheme.onSurfaceVariant,
                            colorScheme.surfaceContainerHighest,
                          ),
                        };

                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            lote.productoNombre ?? 'Producto',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${lote.codigoLote}'
                                            '${lote.marcaNombre != null ? ' • ${lote.marcaNombre}' : ''}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color:
                                                  colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: badgeBg,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        badgeText,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: badgeColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 6,
                                  children: [
                                    Text(
                                      'Stock: ${_formatQty(lote.cantidadDisponible)} / ${_formatQty(lote.cantidadInicial)}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Compra: ${MoonveFormatters.money(lote.precioCompra)}',
                                    ),
                                    Text(
                                      'Venta: ${MoonveFormatters.money(lote.precioVenta)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Compra: ${MoonveFormatters.date(lote.fechaCompra)}'
                                        '${lote.fechaVencimiento != null ? ' • Vence: ${MoonveFormatters.date(lote.fechaVencimiento!)}' : ''}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    if (lote.cantidadDisponible > 0)
                                      TextButton.icon(
                                        onPressed: () =>
                                            _openSalidaManual(lote: lote),
                                        icon: const Icon(
                                          Icons.remove_circle_outline_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Salida'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
