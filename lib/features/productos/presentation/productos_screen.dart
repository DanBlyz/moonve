import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/barcode_scanner_screen.dart';
import '../../catalogos/data/catalogos_repository.dart';
import '../../catalogos/domain/catalogos_models.dart';
import '../../catalogos/presentation/categorias_screen.dart';
import '../data/productos_repository.dart';
import '../domain/producto_model.dart';
import 'producto_detail_screen.dart';
import 'producto_form_sheet.dart';

/// Pantalla principal del Módulo 01 — Productos (Pestaña 1 de la barra inferior).
class ProductosScreen extends StatefulWidget {
  const ProductosScreen({
    super.key,
    this.productosRepo,
    this.catalogosRepo,
  });

  final ProductosRepository? productosRepo;
  final CatalogosRepository? catalogosRepo;

  @override
  State<ProductosScreen> createState() => _ProductosScreenState();
}

class _ProductosScreenState extends State<ProductosScreen> {
  late final ProductosRepository _productosRepo;
  late final CatalogosRepository _catalogosRepo;
  final _searchCtrl = TextEditingController();

  List<ProductoModel> _productos = const [];
  List<CategoriaModel> _categorias = const [];
  int? _selectedCategoriaId;
  bool _soloStockBajo = false;
  int _lastInventoryVersion = -1;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _productosRepo = widget.productosRepo ?? ProductosRepository();
    _catalogosRepo = widget.catalogosRepo ?? CatalogosRepository();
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
      final results = await Future.wait([
        _productosRepo.listProductos(
          query: _searchCtrl.text,
          categoriaId: _selectedCategoriaId,
          soloStockBajo: _soloStockBajo,
        ),
        _catalogosRepo.listCategorias(),
      ]);
      if (!mounted) return;
      setState(() {
        _productos = results[0] as List<ProductoModel>;
        _categorias = results[1] as List<CategoriaModel>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar productos: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openCreateForm({String? initialBarcode}) async {
    final saved = await showProductoFormSheet(
      context,
      productosRepo: _productosRepo,
      catalogosRepo: _catalogosRepo,
      initialBarcode: initialBarcode,
    );
    if (saved != null && mounted) {
      await _load();
    }
  }

  Future<void> _openDetail(ProductoModel producto) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProductoDetailScreen(
          productoId: producto.id,
          repository: _productosRepo,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _scanAndSearch() async {
    final code = await openBarcodeScanner(
      context,
      title: 'Buscar o registrar producto',
    );
    if (code == null || !mounted) return;

    final existing = await _productosRepo.findByBarcode(code);
    if (!mounted) return;

    if (existing != null) {
      await _openDetail(existing);
      return;
    }

    final shouldCreate = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Código no encontrado'),
        content: Text(
          'No existe ningún producto registrado con el código "$code".\n\n'
          '¿Deseas registrar un nuevo producto con este código de barras?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Registrar producto'),
          ),
        ],
      ),
    );
    if (shouldCreate == true && mounted) {
      await _openCreateForm(initialBarcode: code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Productos'),
        actions: [
          IconButton(
            tooltip: 'Escanear código de barras',
            onPressed: _scanAndSearch,
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nuevo producto'),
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
                      hintText: 'Buscar por nombre, código o marca...',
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
                    onPressed: _scanAndSearch,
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
                  label: const Text('Todos'),
                  selected: _selectedCategoriaId == null && !_soloStockBajo,
                  onSelected: (_) {
                    setState(() {
                      _selectedCategoriaId = null;
                      _soloStockBajo = false;
                    });
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: semantic.warning,
                  ),
                  label: const Text('Stock bajo'),
                  selected: _soloStockBajo,
                  onSelected: (value) {
                    setState(() => _soloStockBajo = value);
                    _load();
                  },
                ),
                for (final cat in _categorias) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    avatar: Icon(
                      Icons.circle,
                      size: 10,
                      color: parseCategoryColor(
                        cat.colorHex,
                        colorScheme.primary,
                      ),
                    ),
                    label: Text(cat.nombre),
                    selected: _selectedCategoriaId == cat.id,
                    onSelected: (selected) {
                      setState(
                        () => _selectedCategoriaId = selected ? cat.id : null,
                      );
                      _load();
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _productos.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            size: 56,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Sin productos registrados',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pulsa "Nuevo producto" o escanea un código de barras para comenzar.',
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
                      itemCount: _productos.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final p = _productos[index];
                        final stockColor = p.isSinStock
                            ? semantic.danger
                            : p.isStockBajo
                            ? semantic.warning
                            : semantic.success;
                        final stockBg = p.isSinStock
                            ? semantic.dangerContainer
                            : p.isStockBajo
                            ? semantic.warningContainer
                            : semantic.successContainer;

                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _openDetail(p),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      color: colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.inventory_2_rounded,
                                      color: colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.nombre,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          [
                                            if (p.marcaNombre != null)
                                              p.marcaNombre!,
                                            if (p.categoriaNombre != null)
                                              p.categoriaNombre!,
                                            if (p.codigoBarras != null)
                                              p.codigoBarras!,
                                          ].join(' • '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        MoonveFormatters.money(p.precioVenta),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                          color: colorScheme.primary,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: stockBg,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          'Stock: ${_formatQty(p.stockActual)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: stockColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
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
