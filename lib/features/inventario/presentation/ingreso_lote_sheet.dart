import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/barcode_scanner_screen.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../productos/data/productos_repository.dart';
import '../../productos/domain/producto_model.dart';
import '../../productos/presentation/producto_form_sheet.dart';
import '../data/inventario_repository.dart';
import '../domain/inventario_models.dart';

/// Abre el formulario de registro de ingreso de lote.
///
/// Autocompleta datos al recibir [initialProduct] o escanear código de barras,
/// y actualiza automáticamente `precio_compra` y `precio_venta` en `productos`.
Future<LoteModel?> showIngresoLoteSheet(
  BuildContext context, {
  ProductoModel? initialProduct,
  InventarioRepository? inventarioRepo,
  ProductosRepository? productosRepo,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<LoteModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _IngresoLoteSheet(
      inventarioRepo: inventarioRepo ?? InventarioRepository(),
      productosRepo: productosRepo ?? ProductosRepository(),
      actorUserId: actorUserId,
      initialProduct: initialProduct,
    ),
  );
}

class _IngresoLoteSheet extends StatefulWidget {
  const _IngresoLoteSheet({
    required this.inventarioRepo,
    required this.productosRepo,
    required this.actorUserId,
    this.initialProduct,
  });

  final InventarioRepository inventarioRepo;
  final ProductosRepository productosRepo;
  final int actorUserId;
  final ProductoModel? initialProduct;

  @override
  State<_IngresoLoteSheet> createState() => _IngresoLoteSheetState();
}

class _IngresoLoteSheetState extends State<_IngresoLoteSheet> {
  final _formKey = GlobalKey<FormState>();
  final _codigoLoteCtrl = TextEditingController();
  final _cantidadCtrl = TextEditingController();
  final _precioCompraCtrl = TextEditingController();
  final _precioVentaCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();

  List<ProductoModel> _productos = const [];
  ProductoModel? _selectedProduct;
  DateTime _fechaCompra = DateTime.now();
  DateTime? _fechaVencimiento;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _codigoLoteCtrl.dispose();
    _cantidadCtrl.dispose();
    _precioCompraCtrl.dispose();
    _precioVentaCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final results = await Future.wait([
        widget.productosRepo.listProductos(),
        widget.inventarioRepo.generarCodigoLote(fecha: _fechaCompra),
      ]);
      if (!mounted) return;
      final productos = results[0] as List<ProductoModel>;
      final codigoSugerido = results[1] as String;
      _codigoLoteCtrl.text = codigoSugerido;

      ProductoModel? initial;
      if (widget.initialProduct != null) {
        final match = productos.where((p) => p.id == widget.initialProduct!.id);
        initial = match.isNotEmpty ? match.first : widget.initialProduct;
      }

      setState(() {
        _productos = productos;
        _loading = false;
      });
      if (initial != null) {
        _selectProduct(initial);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al preparar formulario: $e';
        _loading = false;
      });
    }
  }

  void _selectProduct(ProductoModel product) {
    setState(() {
      _selectedProduct = product;
      _precioCompraCtrl.text = product.precioCompra.toStringAsFixed(2);
      _precioVentaCtrl.text = product.precioVenta.toStringAsFixed(2);
      _error = null;
    });
  }

  Future<void> _scanProduct() async {
    final code = await openBarcodeScanner(
      context,
      title: 'Escanear producto para ingreso',
    );
    if (code == null || !mounted) return;

    final found = await widget.productosRepo.findByBarcode(code);
    if (!mounted) return;

    if (found != null) {
      if (!_productos.any((p) => p.id == found.id)) {
        _productos = [..._productos, found];
      }
      _selectProduct(found);
      return;
    }

    final shouldCreate = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Producto no encontrado'),
        content: Text(
          'No existe un producto con el código "$code".\n\n'
          '¿Deseas registrarlo ahora para continuar con el ingreso del lote?',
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
        productosRepo: widget.productosRepo,
        initialBarcode: code,
      );
      if (created != null && mounted) {
        final refreshed = await widget.productosRepo.listProductos();
        if (!mounted) return;
        setState(() => _productos = refreshed);
        _selectProduct(created);
      }
    }
  }

  Future<void> _pickFechaCompra() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _fechaCompra,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _fechaCompra = picked);
    }
  }

  Future<void> _pickFechaVencimiento() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _fechaVencimiento ?? now.add(const Duration(days: 90)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _fechaVencimiento = picked);
    }
  }

  double? _parseDouble(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedProduct == null) {
      setState(() => _error = 'Selecciona o escanea un producto.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final lote = await widget.inventarioRepo.registrarIngresoLote(
        actorUserId: widget.actorUserId,
        productoId: _selectedProduct!.id,
        codigoLote: _codigoLoteCtrl.text,
        fechaCompra: _fechaCompra,
        fechaVencimiento: _fechaVencimiento,
        precioCompra: _parseDouble(_precioCompraCtrl.text) ?? 0,
        precioVenta: _parseDouble(_precioVentaCtrl.text) ?? 0,
        cantidad: _parseDouble(_cantidadCtrl.text) ?? 0,
        observaciones: _obsCtrl.text,
      );

      if (!mounted) return;
      context.read<DataRefreshNotifier>().notifyInventoryChanged();
      Navigator.of(context).pop(lote);
    } on InventarioException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al registrar ingreso: $e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    final p = _selectedProduct;
    final newCompra = _parseDouble(_precioCompraCtrl.text);
    final newVenta = _parseDouble(_precioVentaCtrl.text);
    final preciosCambiaron =
        p != null &&
        ((newCompra != null && (newCompra - p.precioCompra).abs() > 0.001) ||
            (newVenta != null && (newVenta - p.precioVenta).abs() > 0.001));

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
                            'Registrar ingreso (Lote)',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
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
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue:
                                _productos.any((item) => item.id == p?.id)
                                ? p!.id
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Producto *',
                              prefixIcon: Icon(Icons.inventory_2_outlined),
                            ),
                            hint: Text(
                              _productos.isEmpty
                                  ? 'No hay productos registrados'
                                  : 'Seleccionar manualmente',
                            ),
                            items: _productos
                                .map(
                                  (prod) => DropdownMenuItem<int>(
                                    value: prod.id,
                                    child: Text(
                                      '${prod.nombre} (${prod.marcaNombre ?? 'Sin marca'})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (id) {
                              if (id == null) return;
                              final match = _productos.firstWhere(
                                (item) => item.id == id,
                              );
                              _selectProduct(match);
                            },
                            validator: (v) =>
                                v == null ? 'Selecciona un producto' : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 54,
                          child: FilledButton.tonal(
                            onPressed: _scanProduct,
                            child: const Icon(Icons.qr_code_scanner_rounded),
                          ),
                        ),
                      ],
                    ),
                    if (p != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer.withValues(
                            alpha: 0.45,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Actual: Compra ${MoonveFormatters.money(p.precioCompra)} • '
                                'Venta ${MoonveFormatters.money(p.precioVenta)} • '
                                'Stock ${_formatQty(p.stockActual)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _codigoLoteCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Código de lote *',
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Obligatorio'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _cantidadCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Cantidad *',
                              suffixText: p?.unidadMedida ?? '',
                            ),
                            validator: (v) {
                              final parsed = _parseDouble(v ?? '');
                              if (parsed == null || parsed <= 0) {
                                return 'Debe ser > 0';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _pickFechaCompra,
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Fecha compra *',
                                prefixIcon: Icon(Icons.calendar_today_rounded),
                              ),
                              child: Text(MoonveFormatters.date(_fechaCompra)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _pickFechaVencimiento,
                            child: InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Vencimiento (FEFO)',
                                prefixIcon: const Icon(
                                  Icons.event_available_rounded,
                                ),
                                suffixIcon: _fechaVencimiento != null
                                    ? IconButton(
                                        onPressed: () => setState(
                                          () => _fechaVencimiento = null,
                                        ),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                      )
                                    : null,
                              ),
                              child: Text(
                                _fechaVencimiento != null
                                    ? MoonveFormatters.date(_fechaVencimiento!)
                                    : 'Opcional',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _precioCompraCtrl,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Precio compra (Bs) *',
                            ),
                            validator: (v) {
                              final parsed = _parseDouble(v ?? '');
                              if (parsed == null || parsed < 0) {
                                return 'Monto >= 0';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _precioVentaCtrl,
                            onChanged: (_) => setState(() {}),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Precio venta (Bs) *',
                            ),
                            validator: (v) {
                              final parsed = _parseDouble(v ?? '');
                              if (parsed == null || parsed < 0) {
                                return 'Monto >= 0';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    if (preciosCambiaron) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: semantic.infoContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.sync_rounded,
                              size: 18,
                              color: semantic.info,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Los precios del producto se actualizarán automáticamente al guardar este lote.',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: semantic.info,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _obsCtrl,
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Observaciones (factura, nota proveedor)',
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Registrar ingreso de lote'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}
