import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/barcode_scanner_screen.dart';
import '../../cajas/data/cajas_repository.dart';
import '../../cajas/domain/caja_models.dart';
import '../../cajas/presentation/abrir_caja_sheet.dart';
import '../../productos/data/productos_repository.dart';
import '../../productos/domain/producto_model.dart';
import '../data/ventas_repository.dart';
import '../domain/venta_models.dart';
import 'cobro_venta_sheet.dart';
import 'historial_ventas_screen.dart';
import 'venta_detalle_screen.dart';

/// Pantalla principal de la pestaña 3 (`Ventas` — Punto de Venta).
///
/// Integra escáner + búsqueda manual, carrito editable, descuento global en
/// monto fijo (Bs), cobro simple/mixto, FEFO y registro en `movimientos_caja`.
class VentasScreen extends StatefulWidget {
  const VentasScreen({
    super.key,
    this.ventasRepo,
    this.productosRepo,
    this.cajasRepo,
  });

  final VentasRepository? ventasRepo;
  final ProductosRepository? productosRepo;
  final CajasRepository? cajasRepo;

  @override
  State<VentasScreen> createState() => _VentasScreenState();
}

class _VentasScreenState extends State<VentasScreen> {
  late final VentasRepository _ventasRepo;
  late final ProductosRepository _productosRepo;
  late final CajasRepository _cajasRepo;

  final _searchCtrl = TextEditingController();
  final _descuentoCtrl = TextEditingController(text: '0');

  CajaModel? _cajaAbierta;
  List<ProductoModel> _productosCatalogo = const [];
  final List<CartItemModel> _cart = [];
  int _lastInvVersion = -1;
  int _lastCajaVersion = -1;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _ventasRepo = widget.ventasRepo ?? VentasRepository();
    _productosRepo = widget.productosRepo ?? ProductosRepository();
    _cajasRepo = widget.cajasRepo ?? CajasRepository();
    _loadContext();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final notifier = context.watch<DataRefreshNotifier>();
    final shouldReload =
        (_lastInvVersion != -1 &&
            _lastInvVersion != notifier.inventoryVersion) ||
        (_lastCajaVersion != -1 && _lastCajaVersion != notifier.cajaVersion);
    _lastInvVersion = notifier.inventoryVersion;
    _lastCajaVersion = notifier.cajaVersion;
    if (shouldReload) {
      _loadContext();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _descuentoCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadContext() async {
    try {
      final results = await Future.wait([
        _cajasRepo.getCajaAbierta(),
        _productosRepo.listProductos(query: _searchCtrl.text),
      ]);
      if (!mounted) return;
      final productos = results[1] as List<ProductoModel>;

      // Sincronizar precios/stock de ítems ya presentes en el carrito.
      for (var i = 0; i < _cart.length; i++) {
        final match = productos.where((p) => p.id == _cart[i].producto.id);
        if (match.isNotEmpty) {
          _cart[i] = _cart[i].copyWith(producto: match.first);
        }
      }

      setState(() {
        _cajaAbierta = results[0] as CajaModel?;
        _productosCatalogo = productos;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _searchProductos(String value) async {
    final list = await _productosRepo.listProductos(query: value);
    if (!mounted) return;
    setState(() => _productosCatalogo = list);
  }

  double get _subtotal => MoonveFormatters.roundMoney(
    _cart.fold<double>(0, (sum, item) => sum + item.subtotal),
  );

  double get _descuentoRaw =>
      double.tryParse(_descuentoCtrl.text.trim().replaceAll(',', '.')) ?? 0;

  double get _descuentoValido {
    if (_descuentoRaw < 0) return 0;
    if (_descuentoRaw > _subtotal) return _subtotal;
    return MoonveFormatters.roundMoney(_descuentoRaw);
  }

  double get _total =>
      MoonveFormatters.roundMoney((_subtotal - _descuentoValido).clamp(0, double.infinity));

  void _addProductToCart(ProductoModel product, {double delta = 1}) {
    if (product.stockActual <= 0) {
      _showMessage('"${product.nombre}" no tiene stock disponible.');
      return;
    }

    final idx = _cart.indexWhere((i) => i.producto.id == product.id);
    if (idx >= 0) {
      final nuevaCantidad = _cart[idx].cantidad + delta;
      if (nuevaCantidad > product.stockActual) {
        _showMessage(
          'Stock máximo disponible para "${product.nombre}": ${_formatQty(product.stockActual)}.',
        );
        return;
      }
      setState(() {
        _cart[idx] = _cart[idx].copyWith(
          producto: product,
          cantidad: nuevaCantidad,
        );
      });
    } else {
      if (delta > product.stockActual) {
        _showMessage(
          'Stock disponible insuficiente (${_formatQty(product.stockActual)}).',
        );
        return;
      }
      setState(() {
        _cart.add(CartItemModel(producto: product, cantidad: delta));
      });
    }
  }

  void _updateCartQuantity(int index, double nuevaCantidad) {
    final item = _cart[index];
    if (nuevaCantidad <= 0) {
      setState(() => _cart.removeAt(index));
      return;
    }
    if (nuevaCantidad > item.producto.stockActual) {
      _showMessage(
        'Stock máximo disponible: ${_formatQty(item.producto.stockActual)}.',
      );
      return;
    }
    setState(() {
      _cart[index] = item.copyWith(cantidad: nuevaCantidad);
    });
  }

  Future<void> _editQuantityDialog(int index) async {
    final item = _cart[index];
    final ctrl = TextEditingController(text: _formatQty(item.cantidad));
    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.producto.nombre),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Cantidad (disp: ${_formatQty(item.producto.stockActual)})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = double.tryParse(
                ctrl.text.trim().replaceAll(',', '.'),
              );
              Navigator.of(dialogContext).pop(parsed);
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) {
      _updateCartQuantity(index, result);
    }
  }

  Future<void> _scanAndAdd() async {
    final code = await openBarcodeScanner(
      context,
      title: 'Escanear producto para vender',
    );
    if (code == null || !mounted) return;

    final product = await _productosRepo.findByBarcode(code);
    if (!mounted) return;

    if (product == null) {
      _showMessage('No se encontró ningún producto con el código "$code".');
      return;
    }

    _addProductToCart(product);
    _showMessage(
      'Agregado: ${product.nombre} (${MoonveFormatters.money(product.precioVenta)})',
    );
  }

  Future<void> _abrirCajaRapido() async {
    final opened = await showAbrirCajaSheet(context, repository: _cajasRepo);
    if (opened != null && mounted) {
      setState(() => _cajaAbierta = opened);
      _showMessage('Caja #${opened.id} abierta. Ya puedes vender.');
    }
  }

  Future<void> _procederAlCobro() async {
    if (_cajaAbierta == null) {
      _showMessage('Abre una caja antes de cobrar una venta.');
      return;
    }
    if (_cart.isEmpty) {
      _showMessage('Agrega productos al carrito primero.');
      return;
    }
    if (_descuentoRaw < 0 || _descuentoRaw > _subtotal) {
      _showMessage('El descuento fijo debe estar entre Bs 0.00 y el subtotal.');
      return;
    }

    final venta = await showCobroVentaSheet(
      context,
      items: List<CartItemModel>.from(_cart),
      subtotal: _subtotal,
      descuentoGlobal: _descuentoValido,
      total: _total,
      ventasRepo: _ventasRepo,
    );

    if (venta != null && mounted) {
      setState(() {
        _cart.clear();
        _descuentoCtrl.text = '0';
        _searchCtrl.clear();
      });
      await _loadContext();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Venta ${venta.venta.numeroRecibo} registrada (${MoonveFormatters.money(venta.venta.total)}).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => VentaDetalleScreen(
            ventaId: venta.venta.id,
            repository: _ventasRepo,
          ),
        ),
      );
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;
    final showingSearch = _searchCtrl.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ventas'),
        actions: [
          if (_cart.isNotEmpty)
            IconButton(
              tooltip: 'Vaciar carrito',
              onPressed: () => setState(() {
                _cart.clear();
                _descuentoCtrl.text = '0';
              }),
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          IconButton(
            tooltip: 'Historial de ventas',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => HistorialVentasScreen(repository: _ventasRepo),
              ),
            ),
            icon: const Icon(Icons.receipt_long_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // Estado de caja abierta / cerrada
                if (_cajaAbierta == null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.warningContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.lock_clock_rounded,
                          color: semantic.warning,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Caja cerrada. Abre una caja para cobrar.',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: semantic.warning,
                            ),
                          ),
                        ),
                        FilledButton(
                          onPressed: _abrirCajaRapido,
                          child: const Text('Abrir'),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.successContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          size: 16,
                          color: semantic.success,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Caja #${_cajaAbierta!.id} abierta • Total ventas turno: '
                          '${MoonveFormatters.money(_cajaAbierta!.totalVentas)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: semantic.success,
                          ),
                        ),
                      ],
                    ),
                  ),

                // Buscador manual + botón destacado de Escáner
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: _searchProductos,
                          decoration: InputDecoration(
                            hintText: 'Buscar producto manualmente...',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: showingSearch
                                ? IconButton(
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      _searchProductos('');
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
                        child: FilledButton.icon(
                          onPressed: _scanAndAdd,
                          icon: const Icon(Icons.qr_code_scanner_rounded),
                          label: const Text('Escanear'),
                        ),
                      ),
                    ],
                  ),
                ),

                // Lista de búsqueda rápida o Carrito
                Expanded(
                  child: showingSearch
                      ? _buildSearchResults(colorScheme, semantic)
                      : _cart.isEmpty
                      ? _buildQuickCatalogEmptyCart(colorScheme, semantic)
                      : _buildCartList(colorScheme),
                ),

                // Resumen inferior fijo + descuento fijo Bs + botón Cobrar
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    border: Border(top: BorderSide(color: colorScheme.outline)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Subtotal: ${MoonveFormatters.money(_subtotal)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Total: ${MoonveFormatters.money(_total)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: colorScheme.primary,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 120,
                            child: TextField(
                              controller: _descuentoCtrl,
                              onChanged: (_) => setState(() {}),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Desc. (Bs)',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton.icon(
                            onPressed: (_cart.isEmpty || _cajaAbierta == null)
                                ? null
                                : _procederAlCobro,
                            icon: const Icon(Icons.point_of_sale_rounded),
                            label: const Text('Cobrar'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSearchResults(
    ColorScheme colorScheme,
    MoonveSemanticColors semantic,
  ) {
    if (_productosCatalogo.isEmpty) {
      return const Center(child: Text('No se encontraron productos.'));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemCount: _productosCatalogo.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final p = _productosCatalogo[index];
        return Card(
          child: ListTile(
            title: Text(
              p.nombre,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${MoonveFormatters.money(p.precioVenta)} • Stock: ${_formatQty(p.stockActual)}',
              style: TextStyle(
                color: p.isSinStock
                    ? semantic.danger
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: FilledButton.tonalIcon(
              onPressed: p.isSinStock
                  ? null
                  : () {
                      _addProductToCart(p);
                      _searchCtrl.clear();
                      _searchProductos('');
                    },
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
              label: const Text('Agregar'),
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickCatalogEmptyCart(
    ColorScheme colorScheme,
    MoonveSemanticColors semantic,
  ) {
    final disponibles = _productosCatalogo
        .where((p) => p.stockActual > 0)
        .toList();

    if (disponibles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.shopping_cart_outlined,
                size: 56,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'Carrito vacío',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Registra productos e ingresos de lotes para comenzar a vender, o escanea un código de barras.',
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Text(
          'Selección rápida (toca para agregar al carrito)',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ...disponibles.take(20).map(
          (p) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => _addProductToCart(p),
                title: Text(
                  p.nombre,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${p.marcaNombre ?? 'Sin marca'} • Stock: ${_formatQty(p.stockActual)}',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.isStockBajo
                        ? semantic.warning
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                trailing: Text(
                  MoonveFormatters.money(p.precioVenta),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCartList(ColorScheme colorScheme) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemCount: _cart.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = _cart[index];
        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.producto.nombre,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${MoonveFormatters.money(item.producto.precioVenta)} c/u • '
                        'Disp: ${_formatQty(item.producto.stockActual)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          _updateCartQuantity(index, item.cantidad - 1),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _editQuantityDialog(index),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _formatQty(item.cantidad),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          _updateCartQuantity(index, item.cantidad + 1),
                      icon: const Icon(Icons.add_circle_outline_rounded),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 78,
                  child: Text(
                    MoonveFormatters.money(item.subtotal),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
