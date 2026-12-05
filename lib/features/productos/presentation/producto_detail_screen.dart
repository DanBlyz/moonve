import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../catalogos/presentation/categorias_screen.dart';
import '../../inventario/presentation/ingreso_lote_sheet.dart';
import '../data/productos_repository.dart';
import '../domain/producto_model.dart';
import 'producto_form_sheet.dart';

/// Pantalla de detalle completo de un Producto, mostrando precios vigentes en Bs
/// y sus lotes activos ordenados por estrategia FEFO.
class ProductoDetailScreen extends StatefulWidget {
  const ProductoDetailScreen({
    super.key,
    required this.productoId,
    this.repository,
  });

  final int productoId;
  final ProductosRepository? repository;

  @override
  State<ProductoDetailScreen> createState() => _ProductoDetailScreenState();
}

class _ProductoDetailScreenState extends State<ProductoDetailScreen> {
  late final ProductosRepository _repo;
  ProductoModel? _producto;
  List<LoteProductoResumen> _lotes = const [];
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ProductosRepository();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final results = await Future.wait([
      _repo.getById(widget.productoId),
      _repo.listActiveLotesFefo(widget.productoId),
    ]);
    if (!mounted) return;
    setState(() {
      _producto = results[0] as ProductoModel?;
      _lotes = results[1] as List<LoteProductoResumen>;
      _loading = false;
    });
  }

  Future<void> _edit() async {
    final p = _producto;
    if (p == null) return;
    final saved = await showProductoFormSheet(
      context,
      productosRepo: _repo,
      existing: p,
    );
    if (saved != null && mounted) {
      _changed = true;
      await _load();
    }
  }

  Future<void> _delete() async {
    final p = _producto;
    if (p == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar producto'),
        content: Text(
          '¿Deseas eliminar "${p.nombre}"? Se conservará el historial de lotes, '
          'movimientos y ventas anteriores.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final actorId = context.read<AuthProvider>().currentUser!.id;
    await _repo.softDeleteProducto(actorUserId: actorId, id: p.id);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_changed);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_producto?.nombre ?? 'Detalle de producto'),
          actions: [
            if (_producto != null) ...[
              IconButton(
                tooltip: 'Registrar ingreso (lote)',
                onPressed: () async {
                  final saved = await showIngresoLoteSheet(
                    context,
                    initialProduct: _producto,
                    productosRepo: _repo,
                  );
                  if (saved != null && mounted) {
                    _changed = true;
                    await _load();
                  }
                },
                icon: const Icon(Icons.add_box_outlined),
              ),
              IconButton(
                tooltip: 'Editar',
                onPressed: _edit,
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Eliminar',
                onPressed: _delete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _producto == null
            ? const Center(child: Text('Producto no encontrado.'))
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _buildHeaderCard(context, _producto!, semantic),
                    const SizedBox(height: 16),
                    _buildPricesCard(context, _producto!, semantic),
                    const SizedBox(height: 16),
                    Text(
                      'Lotes activos (orden FEFO)',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_lotes.isEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 36,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Sin lotes activos registrados.',
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Ingresa stock desde la pestaña "Ingresos".',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      ..._lotes.map(
                        (lote) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: ListTile(
                              title: Text(
                                lote.codigoLote,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                'Compra: ${MoonveFormatters.date(lote.fechaCompra)}'
                                '${lote.fechaVencimiento != null ? ' • Vence: ${MoonveFormatters.date(lote.fechaVencimiento!)}' : ' • Sin vencimiento'}\n'
                                'Costo: ${MoonveFormatters.money(lote.precioCompra)} • Venta: ${MoonveFormatters.money(lote.precioVenta)}',
                              ),
                              trailing: Chip(
                                label: Text(
                                  '${_formatQty(lote.cantidadDisponible)} disp.',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildHeaderCard(
    BuildContext context,
    ProductoModel p,
    MoonveSemanticColors semantic,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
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
    final stockLabel = p.isSinStock
        ? 'Agotado'
        : p.isStockBajo
        ? 'Stock bajo'
        : 'Disponible';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.nombre,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${p.marcaNombre ?? 'Sin marca'} • ${p.empresaNombre ?? ''}',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: stockBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$stockLabel: ${_formatQty(p.stockActual)}',
                    style: TextStyle(
                      color: stockColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (p.codigoBarras != null)
                  Chip(
                    avatar: const Icon(Icons.qr_code_2_rounded, size: 16),
                    label: Text(p.codigoBarras!),
                  ),
                Chip(
                  avatar: const Icon(Icons.straighten_rounded, size: 16),
                  label: Text(p.unidadMedida),
                ),
                if (p.categoriaNombre != null)
                  Chip(
                    avatar: Icon(
                      Icons.circle,
                      size: 12,
                      color: parseCategoryColor(
                        p.categoriaColorHex,
                        colorScheme.primary,
                      ),
                    ),
                    label: Text(p.categoriaNombre!),
                  ),
              ],
            ),
            if (p.descripcion != null && p.descripcion!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                p.descripcion!,
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPricesCard(
    BuildContext context,
    ProductoModel p,
    MoonveSemanticColors semantic,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: _PriceKpi(
                label: 'Precio compra',
                value: MoonveFormatters.money(p.precioCompra),
              ),
            ),
            Expanded(
              child: _PriceKpi(
                label: 'Precio venta',
                value: MoonveFormatters.money(p.precioVenta),
                highlight: true,
              ),
            ),
            Expanded(
              child: _PriceKpi(
                label: 'Ganancia',
                value: MoonveFormatters.money(p.gananciaUnitaria),
                color: p.gananciaUnitaria >= 0
                    ? semantic.success
                    : semantic.danger,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}

class _PriceKpi extends StatelessWidget {
  const _PriceKpi({
    required this.label,
    required this.value,
    this.highlight = false,
    this.color,
  });

  final String label;
  final String value;
  final bool highlight;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: color ?? (highlight ? colorScheme.primary : null),
          ),
        ),
      ],
    );
  }
}
