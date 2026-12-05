import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/barcode_scanner_screen.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../catalogos/data/catalogos_repository.dart';
import '../../catalogos/domain/catalogos_models.dart';
import '../../catalogos/presentation/categorias_screen.dart';
import '../../catalogos/presentation/marcas_proveedores_screen.dart';
import '../data/productos_repository.dart';
import '../domain/producto_model.dart';

/// Abre el modal reutilizable para crear o editar un producto.
///
/// Devuelve el [ProductoModel] guardado o `null` si se canceló.
Future<ProductoModel?> showProductoFormSheet(
  BuildContext context, {
  ProductosRepository? productosRepo,
  CatalogosRepository? catalogosRepo,
  ProductoModel? existing,
  String? initialBarcode,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<ProductoModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ProductoFormSheet(
      productosRepo: productosRepo ?? ProductosRepository(),
      catalogosRepo: catalogosRepo ?? CatalogosRepository(),
      actorUserId: actorUserId,
      existing: existing,
      initialBarcode: initialBarcode,
    ),
  );
}

class _ProductoFormSheet extends StatefulWidget {
  const _ProductoFormSheet({
    required this.productosRepo,
    required this.catalogosRepo,
    required this.actorUserId,
    this.existing,
    this.initialBarcode,
  });

  final ProductosRepository productosRepo;
  final CatalogosRepository catalogosRepo;
  final int actorUserId;
  final ProductoModel? existing;
  final String? initialBarcode;

  @override
  State<_ProductoFormSheet> createState() => _ProductoFormSheetState();
}

class _ProductoFormSheetState extends State<_ProductoFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _barcodeCtrl;
  late final TextEditingController _nombreCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _precioCompraCtrl;
  late final TextEditingController _precioVentaCtrl;
  late final TextEditingController _stockMinCtrl;

  ProductoModel? _editingProduct;
  List<MarcaProveedorModel> _marcas = const [];
  List<CategoriaModel> _categorias = const [];
  int? _marcaProveedorId;
  int? _categoriaId;
  String _unidadMedida = 'UNIDAD';
  bool _loadingCatalogs = true;
  bool _saving = false;
  String? _error;

  bool get _isEditing => _editingProduct != null;

  @override
  void initState() {
    super.initState();
    _editingProduct = widget.existing;
    final p = _editingProduct;
    _barcodeCtrl = TextEditingController(
      text: p?.codigoBarras ?? widget.initialBarcode ?? '',
    );
    _nombreCtrl = TextEditingController(text: p?.nombre ?? '');
    _descCtrl = TextEditingController(text: p?.descripcion ?? '');
    _precioCompraCtrl = TextEditingController(
      text: p != null ? p.precioCompra.toStringAsFixed(2) : '',
    );
    _precioVentaCtrl = TextEditingController(
      text: p != null ? p.precioVenta.toStringAsFixed(2) : '',
    );
    _stockMinCtrl = TextEditingController(
      text: p != null ? _formatNumber(p.stockMinimo) : '5',
    );
    _marcaProveedorId = p?.marcaProveedorId;
    _categoriaId = p?.categoriaId;
    _unidadMedida = p?.unidadMedida ?? 'UNIDAD';
    _loadCatalogs();
  }

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    _nombreCtrl.dispose();
    _descCtrl.dispose();
    _precioCompraCtrl.dispose();
    _precioVentaCtrl.dispose();
    _stockMinCtrl.dispose();
    super.dispose();
  }

  String _formatNumber(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';

  Future<void> _loadCatalogs() async {
    setState(() => _loadingCatalogs = true);
    try {
      final results = await Future.wait([
        widget.catalogosRepo.listMarcasProveedores(),
        widget.catalogosRepo.listCategorias(),
      ]);
      if (!mounted) return;
      final marcas = results[0] as List<MarcaProveedorModel>;
      final categorias = results[1] as List<CategoriaModel>;
      setState(() {
        _marcas = marcas;
        _categorias = categorias;
        if (_marcaProveedorId == null && marcas.isNotEmpty) {
          _marcaProveedorId = marcas.first.id;
        }
        _loadingCatalogs = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar catálogos: $e';
        _loadingCatalogs = false;
      });
    }
  }

  Future<void> _scanBarcode() async {
    final code = await openBarcodeScanner(
      context,
      title: 'Escanear código de producto',
    );
    if (code == null || !mounted) return;

    final existing = await widget.productosRepo.findByBarcode(code);
    if (!mounted) return;

    if (existing != null && existing.id != _editingProduct?.id) {
      final loadExisting = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Producto ya registrado'),
          content: Text(
            'El código "$code" pertenece a "${existing.nombre}" '
            '(${MoonveFormatters.money(existing.precioVenta)}).\n\n'
            '¿Deseas cargar sus datos para editarlo?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Cargar producto'),
            ),
          ],
        ),
      );
      if (loadExisting == true && mounted) {
        setState(() {
          _editingProduct = existing;
          _barcodeCtrl.text = existing.codigoBarras ?? code;
          _nombreCtrl.text = existing.nombre;
          _descCtrl.text = existing.descripcion ?? '';
          _precioCompraCtrl.text = existing.precioCompra.toStringAsFixed(2);
          _precioVentaCtrl.text = existing.precioVenta.toStringAsFixed(2);
          _stockMinCtrl.text = _formatNumber(existing.stockMinimo);
          _marcaProveedorId = existing.marcaProveedorId;
          _categoriaId = existing.categoriaId;
          _unidadMedida = existing.unidadMedida;
          _error = null;
        });
      }
      return;
    }

    setState(() {
      _barcodeCtrl.text = code;
      _error = null;
    });
  }

  Future<void> _quickCreateMarca() async {
    final created = await showMarcaProveedorFormSheet(
      context,
      repository: widget.catalogosRepo,
    );
    if (created != null && mounted) {
      await _loadCatalogs();
      if (!mounted) return;
      setState(() => _marcaProveedorId = created.id);
    }
  }

  Future<void> _quickCreateCategoria() async {
    final created = await showCategoriaFormSheet(
      context,
      repository: widget.catalogosRepo,
    );
    if (created != null && mounted) {
      await _loadCatalogs();
      if (!mounted) return;
      setState(() => _categoriaId = created.id);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_marcaProveedorId == null) {
      setState(
        () => _error = 'Debes seleccionar o crear una Marca - Proveedor.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final precioCompra = _parseDouble(_precioCompraCtrl.text) ?? 0;
    final precioVenta = _parseDouble(_precioVentaCtrl.text) ?? 0;
    final stockMin = _parseDouble(_stockMinCtrl.text) ?? 0;

    try {
      final ProductoModel saved;
      if (_isEditing) {
        saved = await widget.productosRepo.updateProducto(
          actorUserId: widget.actorUserId,
          id: _editingProduct!.id,
          nombre: _nombreCtrl.text,
          marcaProveedorId: _marcaProveedorId!,
          categoriaId: _categoriaId,
          codigoBarras: _barcodeCtrl.text,
          descripcion: _descCtrl.text,
          unidadMedida: _unidadMedida,
          precioCompra: precioCompra,
          precioVenta: precioVenta,
          stockMinimo: stockMin,
        );
      } else {
        saved = await widget.productosRepo.createProducto(
          actorUserId: widget.actorUserId,
          nombre: _nombreCtrl.text,
          marcaProveedorId: _marcaProveedorId!,
          categoriaId: _categoriaId,
          codigoBarras: _barcodeCtrl.text,
          descripcion: _descCtrl.text,
          unidadMedida: _unidadMedida,
          precioCompra: precioCompra,
          precioVenta: precioVenta,
          stockMinimo: stockMin,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ProductosException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al guardar producto: $e';
        _saving = false;
      });
    }
  }

  double? _parseDouble(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.'));

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    final compra = _parseDouble(_precioCompraCtrl.text) ?? 0;
    final venta = _parseDouble(_precioVentaCtrl.text) ?? 0;
    final ganancia = venta - compra;
    final margen = venta > 0 ? (ganancia / venta) * 100 : 0;

    final unidades = <String>{
      ...unidadesMedidaComunes,
      _unidadMedida,
    }.toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: _loadingCatalogs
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
                            _isEditing ? 'Editar producto' : 'Nuevo producto',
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
                          child: TextFormField(
                            controller: _barcodeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Código de barras',
                              hintText: 'Escanear o escribir',
                              prefixIcon: Icon(Icons.qr_code_2_rounded),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 54,
                          child: FilledButton.tonalIcon(
                            onPressed: _scanBarcode,
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label: const Text('Escanear'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nombreCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Nombre del producto *',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: _marcas.any((m) => m.id == _marcaProveedorId)
                                ? _marcaProveedorId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Marca - Proveedor *',
                            ),
                            hint: Text(
                              _marcas.isEmpty
                                  ? 'Crea una marca con +'
                                  : 'Seleccionar',
                            ),
                            items: _marcas
                                .map(
                                  (m) => DropdownMenuItem<int>(
                                    value: m.id,
                                    child: Text(
                                      m.etiquetaCompleta,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) =>
                                setState(() => _marcaProveedorId = value),
                            validator: (v) =>
                                v == null ? 'Obligatorio' : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 54,
                          child: OutlinedButton(
                            onPressed: _quickCreateMarca,
                            child: const Icon(Icons.add_rounded),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int?>(
                            initialValue: _categorias.any((c) => c.id == _categoriaId)
                                ? _categoriaId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Categoría (opcional)',
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('Sin categoría'),
                              ),
                              ..._categorias.map(
                                (c) => DropdownMenuItem<int?>(
                                  value: c.id,
                                  child: Text(
                                    c.nombre,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _categoriaId = value),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 54,
                          child: OutlinedButton(
                            onPressed: _quickCreateCategoria,
                            child: const Icon(Icons.add_rounded),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: _unidadMedida,
                            decoration: const InputDecoration(
                              labelText: 'Unidad de medida',
                            ),
                            items: unidades
                                .map(
                                  (u) => DropdownMenuItem<String>(
                                    value: u,
                                    child: Text(u),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _unidadMedida = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _stockMinCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Stock mínimo',
                            ),
                            validator: (v) {
                              final parsed = _parseDouble(v ?? '');
                              if (parsed == null || parsed < 0) {
                                return 'Valor >= 0';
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
                    if (venta > 0 || compra > 0) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: ganancia >= 0
                              ? semantic.successContainer
                              : semantic.dangerContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              ganancia >= 0
                                  ? Icons.trending_up_rounded
                                  : Icons.trending_down_rounded,
                              size: 18,
                              color: ganancia >= 0
                                  ? semantic.success
                                  : semantic.danger,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Ganancia unitaria: ${MoonveFormatters.money(ganancia)} '
                                '(${margen.toStringAsFixed(1)}%)',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: ganancia >= 0
                                      ? semantic.success
                                      : semantic.danger,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _descCtrl,
                      maxLines: 2,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Descripción (sabor, tamaño, notas)',
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.save_rounded),
                      label: Text(
                        _isEditing ? 'Guardar cambios' : 'Registrar producto',
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
